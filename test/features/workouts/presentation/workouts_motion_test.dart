import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fittrack/core/motion/ambient_ticker_controller.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/home/domain/home_dashboard_repository.dart';
import 'package:fittrack/features/home/presentation/home_dashboard_repository_scope.dart';
import 'package:fittrack/features/workouts/data/exercise_repository.dart';
import 'package:fittrack/features/workouts/domain/workout_models.dart';
import 'package:fittrack/features/workouts/domain/workout_repositories.dart';
import 'package:fittrack/features/workouts/presentation/exercise_repository_scope.dart';
import 'package:fittrack/features/workouts/presentation/workout_logging_page.dart';
import 'package:fittrack/features/workouts/presentation/workout_repository_scope.dart';
import 'package:fittrack/features/workouts/presentation/workout_templates_page.dart';
import 'package:fittrack/features/workouts/presentation/workouts_page.dart';
import 'package:fittrack/core/motion/fit_track_ambient_backdrop.dart';
import 'package:fittrack/core/motion/fit_track_animated_gradient.dart';
import 'package:fittrack/core/motion/fit_track_energy_pulse.dart';
import 'package:fittrack/core/motion/fit_track_flowing_lines.dart';

const _ownerId = '123e4567-e89b-42d3-a456-426614174000';
const _templateId = '123e4567-e89b-42d3-a456-426614174099';
final _referenceTime = DateTime.utc(2026, 12, 22, 9);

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

class _FakeSessionRepository
    implements WorkoutSessionRepository, WorkoutHistoryRepository {
  @override
  Future<WorkoutResult<List<WorkoutSession>>> history({
    WorkoutSessionStatus? status,
    DateTime? from,
    DateTime? through,
    WorkoutSession? before,
    int limit = 20,
  }) async => const WorkoutSuccess([]);

  @override
  Future<WorkoutResult<List<WorkoutSessionExercise>>> exercisesForSessions(
    List<String> sessionIds,
  ) async => const WorkoutSuccess([]);

  @override
  Future<WorkoutResult<List<WorkoutPreviousPerformance>>> previousPerformance(
    String sessionId,
  ) async => const WorkoutSuccess([]);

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
  }) async => const WorkoutFailure(WorkoutFailureKind.unexpected);

  @override
  Future<WorkoutResult<WorkoutSession?>> activeSession() async =>
      const WorkoutSuccess(null);

  @override
  Future<WorkoutResult<WorkoutSession?>> getSession(String id) async =>
      const WorkoutSuccess(null);

  @override
  Future<WorkoutResult<WorkoutSession>> updateSession(
    String id, {
    required String name,
    required String? notes,
  }) async => const WorkoutFailure(WorkoutFailureKind.unexpected);

  @override
  Future<WorkoutResult<WorkoutSession>> completeSession(
    String id, {
    int? recordedDurationSeconds,
    WorkoutDurationSource durationSource = WorkoutDurationSource.none,
  }) async => const WorkoutFailure(WorkoutFailureKind.unexpected);

  @override
  Future<WorkoutResult<WorkoutSession>> abandonSession(String id) async =>
      const WorkoutFailure(WorkoutFailureKind.unexpected);

  @override
  Future<WorkoutResult<List<WorkoutSessionExercise>>> sessionExercises(
    String sessionId,
  ) async => const WorkoutSuccess([]);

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
  ) async => const WorkoutSuccess([]);
}

class _FakeSetRepository
    implements WorkoutSetRepository, WorkoutSetBatchRepository {
  @override
  Future<WorkoutResult<List<WorkoutSet>>> setsForExercises(
    List<String> sessionExerciseIds,
  ) async => const WorkoutSuccess([]);

  @override
  Future<WorkoutResult<List<WorkoutSet>>> listSets(
    String sessionExerciseId,
  ) async => const WorkoutSuccess([]);

  @override
  Future<WorkoutResult<WorkoutSet>> saveSet(
    String sessionExerciseId,
    WorkoutSetDraft draft,
  ) async => const WorkoutFailure(WorkoutFailureKind.unexpected);

  @override
  Future<WorkoutResult<void>> deleteSet(String id) async =>
      const WorkoutSuccess(null);
}

class _FakeTemplateRepository implements WorkoutTemplateRepository {
  _FakeTemplateRepository({this.templates = const []});

  final List<WorkoutTemplate> templates;

  @override
  Future<WorkoutResult<List<WorkoutTemplate>>> listTemplates() async =>
      WorkoutSuccess(templates);

  @override
  Future<WorkoutResult<WorkoutTemplate?>> getTemplate(String id) async =>
      const WorkoutSuccess(null);

  @override
  Future<WorkoutResult<WorkoutTemplate>> createTemplate(
    WorkoutTemplateDraft draft,
  ) async => const WorkoutFailure(WorkoutFailureKind.unexpected);

  @override
  Future<WorkoutResult<WorkoutTemplate>> updateTemplate(
    String id,
    WorkoutTemplateDraft draft,
  ) async => const WorkoutFailure(WorkoutFailureKind.unexpected);

  @override
  Future<WorkoutResult<void>> deleteTemplate(String id) async =>
      const WorkoutSuccess(null);
}

Widget _buildWorkoutsHarness({
  required ThemeData theme,
  required LocalExerciseRepository exercises,
  required _FakeSessionRepository sessions,
  required _FakeSetRepository sets,
  required _FakeTemplateRepository templates,
  required HomeDashboardRepository dashboard,
  MediaQueryData? mediaQueryData,
  bool visible = true,
  bool ambientEnabled = true,
  bool? reducedMotion,
  Widget? child,
}) {
  final content = ExerciseRepositoryScope(
    repository: exercises,
    child: WorkoutRepositoryScope(
      repositories: WorkoutRepositories(
        templates: templates,
        sessions: sessions,
        sets: sets,
      ),
      child: HomeDashboardRepositoryScope(
        repository: dashboard,
        child: Scaffold(body: child ?? WorkoutsPage(visible: visible)),
      ),
    ),
  );

  final scoped = FitTrackMotionScope(
    config: FitTrackMotionConfig(
      ambientEnabled: ambientEnabled,
      reducedMotion: reducedMotion,
    ),
    child: content,
  );

  return MaterialApp(
    theme: theme,
    home: mediaQueryData == null
        ? scoped
        : MediaQuery(data: mediaQueryData, child: scoped),
  );
}

WorkoutTemplate _sampleTemplate(LocalExerciseRepository exercises) {
  final first = exercises.getAllBuiltInExercises().first;
  return WorkoutTemplate(
    id: _templateId,
    ownerId: _ownerId,
    name: 'Upper Push',
    createdAt: _referenceTime,
    updatedAt: _referenceTime,
    exercises: [
      WorkoutTemplateExercise(
        id: '123e4567-e89b-42d3-a456-426614174098',
        templateId: _templateId,
        exercise: WorkoutExerciseReference(
          exerciseId: first.id,
          isCustom: false,
        ),
        order: 1,
        plannedSets: 3,
        targetRepetitions: 10,
        targetWeightKg: 50,
      ),
    ],
  );
}

void main() {
  group('Workout Library, Log Workout & Templates ambient animations', () {
    testWidgets(
      'Library integrates Style E gradient and Style C flowing lines on one shared controller while keeping exercise cards static',
      (tester) async {
        final exercises = const LocalExerciseRepository();
        final sessions = _FakeSessionRepository();
        final sets = _FakeSetRepository();
        final templates = _FakeTemplateRepository(
          templates: [_sampleTemplate(exercises)],
        );
        final dashboard = HomeDashboardRepository(
          currentUserId: () => _ownerId,
          workouts: sessions,
        );
        addTearDown(dashboard.dispose);

        for (final theme in [AppTheme.light, AppTheme.dark]) {
          await tester.pumpWidget(
            _buildWorkoutsHarness(
              theme: theme,
              exercises: exercises,
              sessions: sessions,
              sets: sets,
              templates: templates,
              dashboard: dashboard,
            ),
          );
          await _pumpSettleSafe(tester);

          final libraryHost = find.byKey(
            const Key('exercise_library_motion_host'),
          );
          final libraryBackdrop = find.byKey(
            const Key('exercise_library_header_motion_backdrop'),
          );
          expect(libraryHost, findsOneWidget);
          expect(libraryBackdrop, findsOneWidget);
          expect(find.byType(AmbientMotionHost), findsOneWidget);
          expect(find.byType(FitTrackAmbientBackdrop), findsOneWidget);

          final gradient = tester.widget<FitTrackAnimatedGradient>(
            find.descendant(
              of: libraryBackdrop,
              matching: find.byType(FitTrackAnimatedGradient),
            ),
          );
          final flowingLines = tester.widget<FitTrackFlowingLines>(
            find.descendant(
              of: libraryBackdrop,
              matching: find.byType(FitTrackFlowingLines),
            ),
          );
          final controller = _controllerOfBackdrop(
            tester,
            const Key('exercise_library_header_motion_backdrop'),
          );
          expect(identical(gradient.progress, controller.progress), isTrue);
          expect(identical(flowingLines.progress, controller.progress), isTrue);
          expect(controller.isAnimating, isTrue);

          // Decorative layer blocks pointer hits and excludes semantics.
          expect(
            find.descendant(
              of: libraryBackdrop,
              matching: find.byType(IgnorePointer),
            ),
            findsAtLeastNWidgets(1),
          );
          expect(
            find.descendant(
              of: libraryBackdrop,
              matching: find.byType(ExcludeSemantics),
            ),
            findsAtLeastNWidgets(1),
          );

          // Exercise cards remain completely free of ambient animation widgets.
          final firstRow = find.byKey(
            const Key('exercise_item_barbell_bench_press'),
          );
          await tester.scrollUntilVisible(
            firstRow,
            200,
            scrollable: find
                .descendant(
                  of: find.byKey(const Key('exercise_library_scroll')),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          await _pumpSettleSafe(tester);
          expect(
            find.descendant(
              of: firstRow,
              matching: find.byType(FitTrackAnimatedGradient),
            ),
            findsNothing,
          );
          expect(
            find.descendant(
              of: firstRow,
              matching: find.byType(FitTrackFlowingLines),
            ),
            findsNothing,
          );
          expect(
            find.descendant(
              of: firstRow,
              matching: find.byType(FitTrackEnergyPulse),
            ),
            findsNothing,
          );
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
        }
      },
    );

    testWidgets(
      'Log Workout integrates Style A energy pulse behind header and Templates integrates Style E gradient while keeping forms and template cards static',
      (tester) async {
        final exercises = const LocalExerciseRepository();
        final sessions = _FakeSessionRepository();
        final sets = _FakeSetRepository();
        final templates = _FakeTemplateRepository(
          templates: [_sampleTemplate(exercises)],
        );
        final dashboard = HomeDashboardRepository(
          currentUserId: () => _ownerId,
          workouts: sessions,
        );
        addTearDown(dashboard.dispose);

        for (final theme in [AppTheme.light, AppTheme.dark]) {
          await tester.pumpWidget(
            _buildWorkoutsHarness(
              theme: theme,
              exercises: exercises,
              sessions: sessions,
              sets: sets,
              templates: templates,
              dashboard: dashboard,
              child: WorkoutLoggingPage(
                exercises: exercises,
                sessions: sessions,
                sets: sets,
                history: sessions,
                cardio: null,
                dashboard: dashboard,
              ),
            ),
          );
          await _pumpSettleSafe(tester);

          final loggingHost = const Key('workout_logging_motion_host');
          final loggingBackdrop = find.byKey(
            const Key('workout_logging_header_motion_backdrop'),
          );
          expect(find.byKey(loggingHost), findsOneWidget);
          expect(loggingBackdrop, findsOneWidget);
          final pulse = tester.widget<FitTrackEnergyPulse>(
            find.descendant(
              of: loggingBackdrop,
              matching: find.byType(FitTrackEnergyPulse),
            ),
          );
          final loggingController = _controllerOfBackdrop(
            tester,
            const Key('workout_logging_header_motion_backdrop'),
          );
          expect(identical(pulse.progress, loggingController.progress), isTrue);
          expect(loggingController.isAnimating, isTrue);

          // Form fields and primary button stay outside the animated backdrop.
          expect(
            find.descendant(
              of: loggingBackdrop,
              matching: find.byKey(const Key('manual_body_part')),
            ),
            findsNothing,
          );
          expect(
            find.descendant(
              of: loggingBackdrop,
              matching: find.byKey(const Key('save_manual_workout')),
            ),
            findsNothing,
          );

          await tester.pumpWidget(
            _buildWorkoutsHarness(
              theme: theme,
              exercises: exercises,
              sessions: sessions,
              sets: sets,
              templates: templates,
              dashboard: dashboard,
              child: const WorkoutTemplatesPage(),
            ),
          );
          await _pumpSettleSafe(tester);

          final templatesHost = const Key('workout_templates_motion_host');
          final templatesBackdrop = find.byKey(
            const Key('workout_templates_header_motion_backdrop'),
          );
          expect(find.byKey(templatesHost), findsOneWidget);
          expect(templatesBackdrop, findsOneWidget);
          final templatesGradient = tester.widget<FitTrackAnimatedGradient>(
            find.descendant(
              of: templatesBackdrop,
              matching: find.byType(FitTrackAnimatedGradient),
            ),
          );
          final templatesController = _controllerOfBackdrop(
            tester,
            const Key('workout_templates_header_motion_backdrop'),
          );
          expect(
            identical(templatesGradient.progress, templatesController.progress),
            isTrue,
          );
          expect(templatesController.isAnimating, isTrue);

          final templateCard = find.byKey(
            const Key('workout_template_$_templateId'),
          );
          expect(templateCard, findsOneWidget);
          expect(
            find.descendant(
              of: templateCard,
              matching: find.byType(FitTrackAnimatedGradient),
            ),
            findsNothing,
          );
          expect(
            find.descendant(
              of: templateCard,
              matching: find.byType(FitTrackEnergyPulse),
            ),
            findsNothing,
          );
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'nested IndexedStack pauses hidden sections, resumes the same Library controller, and preserves scroll offset',
      (tester) async {
        final exercises = const LocalExerciseRepository();
        final sessions = _FakeSessionRepository();
        final sets = _FakeSetRepository();
        final templates = _FakeTemplateRepository(
          templates: [_sampleTemplate(exercises)],
        );
        final dashboard = HomeDashboardRepository(
          currentUserId: () => _ownerId,
          workouts: sessions,
        );
        addTearDown(dashboard.dispose);

        await tester.pumpWidget(
          _buildWorkoutsHarness(
            theme: AppTheme.light,
            exercises: exercises,
            sessions: sessions,
            sets: sets,
            templates: templates,
            dashboard: dashboard,
          ),
        );
        await _pumpSettleSafe(tester);

        final switcher = find.byKey(const Key('workout_section_switcher'));
        final libraryController = _controllerOfBackdrop(
          tester,
          const Key('exercise_library_header_motion_backdrop'),
        );
        expect(libraryController.isAnimating, isTrue);
        expect(libraryController.isVisible, isTrue);
        expect(libraryController.isTickerModeEnabled, isTrue);

        // Scroll Library and confirm offset is preserved across section switches.
        final libraryScroll = find
            .descendant(
              of: find.byKey(const Key('exercise_library_scroll')),
              matching: find.byType(Scrollable),
            )
            .first;
        await tester.drag(libraryScroll, const Offset(0, -240));
        await _pumpSettleSafe(tester);
        final savedOffset = tester
            .state<ScrollableState>(libraryScroll)
            .position
            .pixels;
        expect(savedOffset, greaterThan(0));

        // Library -> Log Workout.
        await tester.tap(
          find.descendant(of: switcher, matching: find.text('Log Workout')),
        );
        await _pumpSettleSafe(tester);

        final loggingController = _controllerOfBackdrop(
          tester,
          const Key('workout_logging_header_motion_backdrop'),
        );
        expect(libraryController.isAnimating, isFalse);
        expect(libraryController.isVisible, isFalse);
        expect(libraryController.isTickerModeEnabled, isFalse);
        expect(loggingController.isAnimating, isTrue);
        expect(loggingController.isVisible, isTrue);
        expect(loggingController.isTickerModeEnabled, isTrue);

        // Log Workout -> Templates.
        await tester.tap(
          find.descendant(of: switcher, matching: find.text('Templates')),
        );
        await _pumpSettleSafe(tester);

        final templatesController = _controllerOfBackdrop(
          tester,
          const Key('workout_templates_header_motion_backdrop'),
        );
        expect(libraryController.isAnimating, isFalse);
        expect(loggingController.isAnimating, isFalse);
        expect(loggingController.isVisible, isFalse);
        expect(loggingController.isTickerModeEnabled, isFalse);
        expect(templatesController.isAnimating, isTrue);
        expect(templatesController.isVisible, isTrue);
        expect(templatesController.isTickerModeEnabled, isTrue);

        // Templates -> Library resumes the same controller and retains offset.
        await tester.tap(
          find.descendant(of: switcher, matching: find.text('Library')),
        );
        await _pumpSettleSafe(tester);

        expect(
          tester.state<ScrollableState>(libraryScroll).position.pixels,
          closeTo(savedOffset, 1.0),
        );
        expect(libraryController.isAnimating, isTrue);
        expect(libraryController.isVisible, isTrue);
        expect(libraryController.isTickerModeEnabled, isTrue);
        expect(templatesController.isAnimating, isFalse);
        expect(templatesController.isVisible, isFalse);

        tester.state<ScrollableState>(libraryScroll).position.jumpTo(0);
        await tester.pump();

        final resumedLibraryController = _controllerOfBackdrop(
          tester,
          const Key('exercise_library_header_motion_backdrop'),
        );
        expect(identical(resumedLibraryController, libraryController), isTrue);
        expect(resumedLibraryController.isAnimating, isTrue);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'respects reduced motion, FitTrackMotionScope ambientEnabled false, app lifecycle pause/resume, and route coverage',
      (tester) async {
        final exercises = const LocalExerciseRepository();
        final sessions = _FakeSessionRepository();
        final sets = _FakeSetRepository();
        final templates = _FakeTemplateRepository();
        final dashboard = HomeDashboardRepository(
          currentUserId: () => _ownerId,
          workouts: sessions,
        );
        addTearDown(dashboard.dispose);

        await tester.pumpWidget(
          _buildWorkoutsHarness(
            theme: AppTheme.dark,
            exercises: exercises,
            sessions: sessions,
            sets: sets,
            templates: templates,
            dashboard: dashboard,
            mediaQueryData: const MediaQueryData(disableAnimations: true),
          ),
        );
        await _pumpSettleSafe(tester);

        final reducedController = _controllerOfBackdrop(
          tester,
          const Key('exercise_library_header_motion_backdrop'),
        );
        expect(reducedController.isReducedMotion, isTrue);
        expect(reducedController.isAnimating, isFalse);
        expect(
          reducedController.value,
          FitTrackMotion.reducedMotionStaticProgress,
        );

        await tester.pumpWidget(
          _buildWorkoutsHarness(
            theme: AppTheme.light,
            exercises: exercises,
            sessions: sessions,
            sets: sets,
            templates: templates,
            dashboard: dashboard,
            ambientEnabled: false,
          ),
        );
        await _pumpSettleSafe(tester);
        expect(
          _controllerOfBackdrop(
            tester,
            const Key('exercise_library_header_motion_backdrop'),
          ).isAnimating,
          isFalse,
        );

        await tester.pumpWidget(
          _buildWorkoutsHarness(
            theme: AppTheme.light,
            exercises: exercises,
            sessions: sessions,
            sets: sets,
            templates: templates,
            dashboard: dashboard,
          ),
        );
        await _pumpSettleSafe(tester);

        final controller = _controllerOfBackdrop(
          tester,
          const Key('exercise_library_header_motion_backdrop'),
        );
        expect(controller.isAnimating, isTrue);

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

        // Covering with an opaque route pauses ticking via TickerMode.
        final navigator = Navigator.of(
          tester.element(find.byType(WorkoutsPage)),
        );
        navigator.push<void>(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('Covered')),
          ),
        );
        await _pumpSettleSafe(tester);
        expect(controller.isAnimating, isFalse);

        navigator.pop();
        await _pumpSettleSafe(tester);
        expect(controller.isAnimating, isTrue);

        // Unmounting disposes controller cleanly without leaks.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        expect(controller.isDisposed, isTrue);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'supports 320px width with 2.0x text scale, keyboard-open Log Workout form, and pointer pass-through without form/list rebuilds',
      (tester) async {
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(320, 640);

        final exercises = const LocalExerciseRepository();
        final sessions = _FakeSessionRepository();
        final sets = _FakeSetRepository();
        final templates = _FakeTemplateRepository(
          templates: [_sampleTemplate(exercises)],
        );
        final dashboard = HomeDashboardRepository(
          currentUserId: () => _ownerId,
          workouts: sessions,
        );
        addTearDown(dashboard.dispose);

        await tester.pumpWidget(
          _buildWorkoutsHarness(
            theme: AppTheme.dark,
            exercises: exercises,
            sessions: sessions,
            sets: sets,
            templates: templates,
            dashboard: dashboard,
            mediaQueryData: const MediaQueryData(
              size: Size(320, 640),
              textScaler: TextScaler.linear(2.0),
            ),
          ),
        );
        await _pumpSettleSafe(tester);

        // Pointer pass-through on Library search field.
        final searchField = find.byKey(const Key('exercise_search_field'));
        await tester.enterText(searchField, 'bench');
        await _pumpSettleSafe(tester);
        await tester.scrollUntilVisible(
          find.text('Barbell Bench Press'),
          200,
          scrollable: find
              .descendant(
                of: find.byKey(const Key('exercise_library_scroll')),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        expect(find.text('Barbell Bench Press'), findsOneWidget);
        await tester.scrollUntilVisible(
          searchField,
          -200,
          scrollable: find
              .descendant(
                of: find.byKey(const Key('exercise_library_scroll')),
                matching: find.byType(Scrollable),
              )
              .first,
        );

        // Verify ticking animation frames advances progress without recreating
        // the TextEditingController or rebuilding the search widget state.
        final controllerBefore = tester
            .widget<TextField>(searchField)
            .controller;
        final libraryMotionController = _controllerOfBackdrop(
          tester,
          const Key('exercise_library_header_motion_backdrop'),
        );
        final valueBefore = libraryMotionController.value;
        await tester.pump(const Duration(milliseconds: 500));
        expect(libraryMotionController.value, isNot(equals(valueBefore)));
        expect(
          identical(
            tester.widget<TextField>(searchField).controller,
            controllerBefore,
          ),
          isTrue,
        );
        expect(tester.takeException(), isNull);

        // Keyboard-open Log Workout form at 320px + 2.0x text scale.
        await tester.pumpWidget(
          _buildWorkoutsHarness(
            theme: AppTheme.light,
            exercises: exercises,
            sessions: sessions,
            sets: sets,
            templates: templates,
            dashboard: dashboard,
            mediaQueryData: const MediaQueryData(
              size: Size(320, 640),
              textScaler: TextScaler.linear(2.0),
              viewInsets: EdgeInsets.only(bottom: 280),
            ),
            child: WorkoutLoggingPage(
              exercises: exercises,
              sessions: sessions,
              sets: sets,
              history: sessions,
              cardio: null,
              dashboard: dashboard,
            ),
          ),
        );
        await _pumpSettleSafe(tester);
        expect(find.byKey(const Key('manual_workout_heading')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
