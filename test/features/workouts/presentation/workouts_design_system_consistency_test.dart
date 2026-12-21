import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/core/constants/app_spacing.dart';
import 'package:fittrack/core/theme/app_brand_colors.dart';
import 'package:fittrack/core/theme/app_semantic_colors.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/home/domain/home_dashboard_repository.dart';
import 'package:fittrack/features/workouts/data/exercise_repository.dart';
import 'package:fittrack/features/workouts/domain/workout_models.dart';
import 'package:fittrack/features/workouts/domain/workout_repositories.dart';
import 'package:fittrack/features/workouts/presentation/active_workout_page.dart';
import 'package:fittrack/features/workouts/presentation/exercise_repository_scope.dart';
import 'package:fittrack/features/workouts/presentation/workout_history_page.dart';
import 'package:fittrack/features/workouts/presentation/workout_logging_page.dart';
import 'package:fittrack/features/workouts/presentation/workout_repository_scope.dart';
import 'package:fittrack/features/workouts/presentation/workouts_page.dart';
import 'package:fittrack/shared/widgets/app_card.dart';
import 'package:fittrack/shared/widgets/section_header.dart';
import 'package:fittrack/shared/widgets/section_switcher.dart';

const _ownerId = '123e4567-e89b-42d3-a456-426614174000';
const _sessionId = '123e4567-e89b-42d3-a456-426614174100';
const _exerciseRowId = '123e4567-e89b-42d3-a456-426614174101';
const _setId = '123e4567-e89b-42d3-a456-426614174102';
final _referenceTime = DateTime.utc(2026, 12, 8, 10);

WorkoutSession _buildSession({
  WorkoutSessionStatus status = WorkoutSessionStatus.unfinished,
  DateTime? completedAt,
  int? recordedDurationSeconds,
  WorkoutDurationSource durationSource = WorkoutDurationSource.none,
}) => WorkoutSession(
  id: _sessionId,
  ownerId: _ownerId,
  name: 'Upper Body Strength',
  startedAt: _referenceTime,
  completedAt: completedAt,
  recordedDurationSeconds: recordedDurationSeconds,
  durationSource: durationSource,
  status: status,
  notes: 'Focus on controlled tempo.',
);

class _FakeWorkoutSessionRepository
    implements WorkoutSessionRepository, WorkoutHistoryRepository {
  _FakeWorkoutSessionRepository({
    this.session,
    this.exercises = const [],
    this.failReads = false,
  });

  WorkoutSession? session;
  final List<WorkoutSessionExercise> exercises;
  bool failReads;

  @override
  Future<WorkoutResult<List<WorkoutSession>>> history({
    WorkoutSessionStatus? status,
    DateTime? from,
    DateTime? through,
    WorkoutSession? before,
    int limit = 20,
  }) async {
    if (failReads) {
      return const WorkoutFailure(WorkoutFailureKind.unavailable);
    }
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
    for (final item in exercises)
      WorkoutPreviousPerformance(currentExerciseId: item.id),
  ]);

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
      WorkoutSuccess(
        session?.status == WorkoutSessionStatus.unfinished ? session : null,
      );

  @override
  Future<WorkoutResult<WorkoutSession?>> getSession(String id) async =>
      failReads
      ? const WorkoutFailure(WorkoutFailureKind.unavailable)
      : WorkoutSuccess(session?.id == id ? session : null);

  @override
  Future<WorkoutResult<WorkoutSession>> updateSession(
    String id, {
    required String name,
    required String? notes,
  }) async => WorkoutSuccess(session!);

  @override
  Future<WorkoutResult<WorkoutSession>> completeSession(
    String id, {
    int? recordedDurationSeconds,
    WorkoutDurationSource durationSource = WorkoutDurationSource.none,
  }) async => WorkoutSuccess(session!);

  @override
  Future<WorkoutResult<WorkoutSession>> abandonSession(String id) async =>
      WorkoutSuccess(session!);

  @override
  Future<WorkoutResult<List<WorkoutSessionExercise>>> sessionExercises(
    String sessionId,
  ) async => failReads
      ? const WorkoutFailure(WorkoutFailureKind.unavailable)
      : WorkoutSuccess(exercises);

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

class _FakeWorkoutSetRepository
    implements WorkoutSetRepository, WorkoutSetBatchRepository {
  _FakeWorkoutSetRepository({this.setsByExercise = const {}});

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
  Future<WorkoutResult<WorkoutSet>> saveSet(
    String sessionExerciseId,
    WorkoutSetDraft draft,
  ) async => const WorkoutFailure(WorkoutFailureKind.unexpected);

  @override
  Future<WorkoutResult<void>> deleteSet(String id) async =>
      const WorkoutSuccess(null);
}

class _FakeTemplateRepository implements WorkoutTemplateRepository {
  @override
  Future<WorkoutResult<List<WorkoutTemplate>>> listTemplates() async =>
      const WorkoutSuccess([]);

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

Widget _wrapApp({
  required ThemeData theme,
  required Widget home,
  double textScale = 1.0,
}) => MaterialApp(
  theme: theme,
  home: MediaQuery(
    data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
    child: home,
  ),
);

void main() {
  final exerciseRepository = const LocalExerciseRepository();
  final builtInExercise = exerciseRepository.getAllBuiltInExercises().first;

  WorkoutSessionExercise sampleExercise() => WorkoutSessionExercise(
    id: _exerciseRowId,
    sessionId: _sessionId,
    exercise: WorkoutExerciseReference(
      exerciseId: builtInExercise.id,
      isCustom: false,
    ),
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

  group('ActiveWorkoutPage design-system consistency', () {
    for (final entry in <String, ThemeData>{
      'light': AppTheme.light,
      'dark': AppTheme.dark,
    }.entries) {
      testWidgets(
        'renders Midnight Navy status header with Electric Lime accent and destructive actions in ${entry.key} mode',
        (tester) async {
          final session = _buildSession();
          final sessions = _FakeWorkoutSessionRepository(
            session: session,
            exercises: [sampleExercise()],
          );
          final sets = _FakeWorkoutSetRepository(
            setsByExercise: {_exerciseRowId: [sampleSet()]},
          );

          await tester.pumpWidget(
            _wrapApp(
              theme: entry.value,
              home: ActiveWorkoutPage(
                session: session,
                sessionRepository: sessions,
                setRepository: sets,
                exerciseRepository: exerciseRepository,
              ),
            ),
          );
          await tester.pumpAndSettle();

          final brand = entry.value.extension<AppBrandColors>()!;
          final header = tester.widget<Container>(
            find.byKey(const Key('active_workout_status_header')),
          );
          expect(header.color, brand.surface);

          final statusText = tester.widget<Text>(find.text('In progress'));
          expect(statusText.style?.color, brand.electricLime);

          expect(find.byType(SectionHeader), findsOneWidget);

          final constrained = tester
              .widgetList<ConstrainedBox>(find.byType(ConstrainedBox))
              .where(
                (box) => box.constraints.maxWidth == AppSizes.pageContentWide,
              );
          expect(constrained, isNotEmpty);

          final abandonFinder = find.byKey(const Key('abandon_workout'));
          await tester.scrollUntilVisible(
            abandonFinder,
            200,
            scrollable: find
                .descendant(
                  of: find.byType(ListView),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          await tester.pumpAndSettle();

          final abandonButton = tester.widget<OutlinedButton>(abandonFinder);
          expect(
            abandonButton.style?.foregroundColor?.resolve(<WidgetState>{}),
            entry.value.colorScheme.error,
          );
        },
      );
    }

    testWidgets(
      'uses semantic success container when completed and errorContainer card on read failure',
      (tester) async {
        final completed = _buildSession(
          status: WorkoutSessionStatus.completed,
          completedAt: _referenceTime.add(const Duration(minutes: 40)),
          recordedDurationSeconds: 2400,
          durationSource: WorkoutDurationSource.activeTimer,
        );
        final sessions = _FakeWorkoutSessionRepository(
          session: completed,
          exercises: [sampleExercise()],
        );
        final sets = _FakeWorkoutSetRepository(
          setsByExercise: {_exerciseRowId: [sampleSet()]},
        );

        await tester.pumpWidget(
          _wrapApp(
            theme: AppTheme.light,
            home: ActiveWorkoutPage(
              session: completed,
              sessionRepository: sessions,
              setRepository: sets,
              exerciseRepository: exerciseRepository,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final semantic = AppTheme.light.extension<AppSemanticColors>()!;
        final header = tester.widget<Container>(
          find.byKey(const Key('active_workout_status_header')),
        );
        expect(header.color, semantic.successContainer);

        // Now verify themed errorContainer card on read failure
        final failingSessions = _FakeWorkoutSessionRepository(
          session: completed,
          failReads: true,
        );
        await tester.pumpWidget(
          _wrapApp(
            theme: AppTheme.dark,
            home: ActiveWorkoutPage(
              key: const ValueKey('active_workout_read_failure'),
              session: completed,
              sessionRepository: failingSessions,
              setRepository: sets,
              exerciseRepository: exerciseRepository,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final errorCards = tester
            .widgetList<AppCard>(find.byType(AppCard))
            .where((card) => card.color == AppTheme.dark.colorScheme.errorContainer);
        expect(errorCards, isNotEmpty);
        expect(find.text('Retry'), findsOneWidget);
      },
    );

    testWidgets(
      'renders cleanly on narrow 320px viewport at 2.0x text scale without overflow',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final session = _buildSession();
        final sessions = _FakeWorkoutSessionRepository(
          session: session,
          exercises: [sampleExercise()],
        );
        final sets = _FakeWorkoutSetRepository(
          setsByExercise: {_exerciseRowId: [sampleSet()]},
        );

        await tester.pumpWidget(
          _wrapApp(
            theme: AppTheme.dark,
            textScale: 2.0,
            home: ActiveWorkoutPage(
              session: session,
              sessionRepository: sessions,
              setRepository: sets,
              exerciseRepository: exerciseRepository,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('active_workout_status_header')), findsOneWidget);
      },
    );
  });

  group('WorkoutHistoryPage & WorkoutSessionDetailsPage design-system consistency', () {
    for (final entry in <String, ThemeData>{
      'light': AppTheme.light,
      'dark': AppTheme.dark,
    }.entries) {
      testWidgets(
        'applies pageContentWide constraint and semantic completed status in ${entry.key} mode',
        (tester) async {
          final completed = _buildSession(
            status: WorkoutSessionStatus.completed,
            completedAt: _referenceTime.add(const Duration(minutes: 45)),
            recordedDurationSeconds: 2700,
            durationSource: WorkoutDurationSource.activeTimer,
          );
          final sessions = _FakeWorkoutSessionRepository(
            session: completed,
            exercises: [sampleExercise()],
          );
          final sets = _FakeWorkoutSetRepository(
            setsByExercise: {_exerciseRowId: [sampleSet()]},
          );

          await tester.pumpWidget(
            _wrapApp(
              theme: entry.value,
              home: WorkoutSessionDetailsPage(
                sessionId: _sessionId,
                sessions: sessions,
                sets: sets,
                exercises: exerciseRepository,
              ),
            ),
          );
          await tester.pumpAndSettle();

          final semantic = entry.value.extension<AppSemanticColors>()!;
          final completedLabel = tester.widget<Text>(find.text('Completed'));
          expect(completedLabel.style?.color, semantic.success);

          final constrained = tester
              .widgetList<ConstrainedBox>(find.byType(ConstrainedBox))
              .where(
                (box) => box.constraints.maxWidth == AppSizes.pageContentWide,
              );
          expect(constrained, isNotEmpty);
        },
      );
    }

    testWidgets(
      'WorkoutHistoryPage shows errorContainer panel on failure and survives 320px @ 2.0x text scale',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final sessions = _FakeWorkoutSessionRepository(failReads: true);
        final sets = _FakeWorkoutSetRepository();

        await tester.pumpWidget(
          _wrapApp(
            theme: AppTheme.light,
            textScale: 2.0,
            home: WorkoutHistoryPage(
              sessions: sessions,
              sets: sets,
              exercises: exerciseRepository,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        await tester.scrollUntilVisible(
          find.byType(AppCard),
          200,
          scrollable: find
              .descendant(
                of: find.byKey(const Key('workout_history_list')),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        final errorCards = tester
            .widgetList<AppCard>(find.byType(AppCard))
            .where((card) => card.color == AppTheme.light.colorScheme.errorContainer);
        expect(errorCards, isNotEmpty);
      },
    );
  });

  group('WorkoutsPage & WorkoutLoggingPage design-system consistency', () {
    testWidgets(
      'preserves SectionSwitcher and renders emphasized Midnight Navy duration tile on narrow 320px @ 2.0x',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final today = DateTime.now();
        final completedToday = WorkoutSession(
          id: _sessionId,
          ownerId: _ownerId,
          name: 'Morning Lift',
          startedAt: DateTime(today.year, today.month, today.day, 8).toUtc(),
          completedAt: DateTime(today.year, today.month, today.day, 8, 30).toUtc(),
          recordedDurationSeconds: 1800,
          durationSource: WorkoutDurationSource.userEntered,
          status: WorkoutSessionStatus.completed,
        );
        final sessions = _FakeWorkoutSessionRepository(
          session: completedToday,
          exercises: [sampleExercise()],
        );
        final sets = _FakeWorkoutSetRepository(
          setsByExercise: {_exerciseRowId: [sampleSet()]},
        );
        final dashboard = HomeDashboardRepository(
          currentUserId: () => _ownerId,
          workouts: sessions,
        );

        await tester.pumpWidget(
          ExerciseRepositoryScope(
            repository: exerciseRepository,
            child: WorkoutRepositoryScope(
              repositories: WorkoutRepositories(
                templates: _FakeTemplateRepository(),
                sessions: sessions,
                sets: sets,
              ),
              child: _wrapApp(
                theme: AppTheme.light,
                textScale: 2.0,
                home: Scaffold(
                  body: WorkoutLoggingPage(
                    exercises: exerciseRepository,
                    sessions: sessions,
                    sets: sets,
                    history: sessions,
                    cardio: null,
                    dashboard: dashboard,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        final brand = AppTheme.light.extension<AppBrandColors>()!;
        final combinedTileText = find.text('Combined recorded duration');
        expect(combinedTileText, findsOneWidget);

        final decoratedAncestor = tester
            .widgetList<Container>(
              find.ancestor(
                of: combinedTileText,
                matching: find.byType(Container),
              ),
            )
            .where((c) {
              final decoration = c.decoration;
              return decoration is BoxDecoration &&
                  decoration.color == brand.surface;
            });
        expect(decoratedAncestor, isNotEmpty);

        final dailyBars = find.byKey(const Key('today_daily_bars'));
        await tester.scrollUntilVisible(
          dailyBars,
          250,
          scrollable: find
              .descendant(
                of: find.byKey(const Key('workout_logging_scroll')),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(dailyBars, findsOneWidget);
        final cardioLabel = find.descendant(
          of: dailyBars,
          matching: find.text('Cardio'),
        );
        final cardioUnavailable = find.descendant(
          of: dailyBars,
          matching: find.text('Unavailable'),
        );
        expect(cardioLabel, findsOneWidget);
        expect(cardioUnavailable, findsOneWidget);
        final cardioLabelRect = tester.getRect(cardioLabel);
        final cardioValueRect = tester.getRect(cardioUnavailable);
        expect(cardioValueRect.top, greaterThan(cardioLabelRect.bottom - 1.0));
      },
    );

    testWidgets(
      'keeps _DailyBars label and value horizontal when wider viewport has space',
      (tester) async {
        tester.view.physicalSize = const Size(840, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final today = DateTime.now();
        final completedToday = WorkoutSession(
          id: _sessionId,
          ownerId: _ownerId,
          name: 'Morning Lift',
          startedAt: DateTime(today.year, today.month, today.day, 8).toUtc(),
          completedAt: DateTime(today.year, today.month, today.day, 8, 30).toUtc(),
          recordedDurationSeconds: 1800,
          durationSource: WorkoutDurationSource.userEntered,
          status: WorkoutSessionStatus.completed,
        );
        final sessions = _FakeWorkoutSessionRepository(
          session: completedToday,
          exercises: [sampleExercise()],
        );
        final sets = _FakeWorkoutSetRepository(
          setsByExercise: {_exerciseRowId: [sampleSet()]},
        );
        final dashboard = HomeDashboardRepository(
          currentUserId: () => _ownerId,
          workouts: sessions,
        );

        await tester.pumpWidget(
          ExerciseRepositoryScope(
            repository: exerciseRepository,
            child: WorkoutRepositoryScope(
              repositories: WorkoutRepositories(
                templates: _FakeTemplateRepository(),
                sessions: sessions,
                sets: sets,
              ),
              child: _wrapApp(
                theme: AppTheme.light,
                textScale: 1.0,
                home: Scaffold(
                  body: WorkoutLoggingPage(
                    exercises: exerciseRepository,
                    sessions: sessions,
                    sets: sets,
                    history: sessions,
                    cardio: null,
                    dashboard: dashboard,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        final dailyBars = find.byKey(const Key('today_daily_bars'));
        await tester.scrollUntilVisible(
          dailyBars,
          250,
          scrollable: find
              .descendant(
                of: find.byKey(const Key('workout_logging_scroll')),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final cardioLabelRect = tester.getRect(
          find.descendant(of: dailyBars, matching: find.text('Cardio')),
        );
        final cardioValueRect = tester.getRect(
          find.descendant(of: dailyBars, matching: find.text('Unavailable')),
        );
        expect(cardioValueRect.left, greaterThan(cardioLabelRect.right));
        expect(cardioValueRect.top, lessThan(cardioLabelRect.bottom));
      },
    );

    testWidgets(
      'WorkoutsPage renders Library in light and dark themes with SectionSwitcher',
      (tester) async {
        for (final theme in [AppTheme.light, AppTheme.dark]) {
          await tester.pumpWidget(
            ExerciseRepositoryScope(
              repository: exerciseRepository,
              child: _wrapApp(
                theme: theme,
                home: const Scaffold(body: WorkoutsPage()),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          expect(find.byType(SectionSwitcher), findsOneWidget);
        }
      },
    );
  });
}
