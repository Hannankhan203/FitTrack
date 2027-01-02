import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/workouts/data/exercise_repository.dart';
import 'package:fittrack/features/workouts/domain/exercise.dart';
import 'package:fittrack/features/workouts/domain/exercise_repository.dart';
import 'package:fittrack/features/workouts/domain/workout_models.dart';
import 'package:fittrack/features/workouts/domain/workout_repositories.dart';
import 'package:fittrack/features/workouts/presentation/active_rest_timer_controller.dart';
import 'package:fittrack/features/workouts/presentation/active_workout_page.dart';
import 'package:fittrack/features/workouts/presentation/exercise_repository_scope.dart';
import 'package:fittrack/features/workouts/presentation/workout_repository_scope.dart';
import 'package:fittrack/features/workouts/presentation/workout_templates_page.dart';
import 'package:fittrack/features/workouts/presentation/workout_history_page.dart';

const ownerId = '123e4567-e89b-42d3-a456-426614174000';
const sessionId = '123e4567-e89b-42d3-a456-426614174100';
const exerciseRow1 = '123e4567-e89b-42d3-a456-426614174101';
const exerciseRow2 = '123e4567-e89b-42d3-a456-426614174102';
const setId1 = '123e4567-e89b-42d3-a456-426614174103';
const templateId = '123e4567-e89b-42d3-a456-426614174104';
const setId2 = '123e4567-e89b-42d3-a456-426614174105';
final now = DateTime.utc(2026, 12, 8, 10);

WorkoutSession _session({
  WorkoutSessionStatus status = WorkoutSessionStatus.unfinished,
  DateTime? completedAt,
  String? sourceTemplateId,
  String? notes,
}) => WorkoutSession(
  id: sessionId,
  ownerId: ownerId,
  sourceTemplateId: sourceTemplateId,
  name: 'Training day',
  startedAt: now,
  completedAt: completedAt,
  status: status,
  notes: notes,
);

class _SessionRepository
    implements WorkoutSessionRepository, WorkoutHistoryRepository {
  _SessionRepository({this.session, this.exercises = const [], this.template});
  WorkoutSession? session;
  List<WorkoutSessionExercise> exercises;
  final WorkoutTemplate? template;
  int next = 200;
  bool failSave = false;
  bool failReads = false;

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
    String id,
  ) async => WorkoutSuccess([
    for (final item in exercises)
      WorkoutPreviousPerformance(currentExerciseId: item.id),
  ]);

  String _id() => '123e4567-e89b-42d3-a456-426614174${(next++).toString()}';

  @override
  Future<WorkoutResult<WorkoutSession>> logManualExercise(
    WorkoutManualExerciseDraft draft,
  ) async => const WorkoutFailure(WorkoutFailureKind.unexpected);

  @override
  Future<WorkoutResult<WorkoutSession>> logManualTemplate(
    WorkoutManualTemplateDraft draft,
  ) async => const WorkoutFailure(WorkoutFailureKind.unexpected);

  @override
  Future<WorkoutResult<void>> deleteManualExercise(String id) async =>
      const WorkoutFailure(WorkoutFailureKind.unexpected);

  WorkoutSessionExercise _entry(
    String id,
    String parent,
    WorkoutExerciseReference reference,
    int order, {
    int plannedSets = 3,
    int? repetitions,
    double? weight,
    WorkoutLoadType? targetLoadType,
    double? targetLoadValue,
    WorkoutLoadUnit? targetLoadUnit,
    WorkoutLoadBasis? targetLoadBasis,
    int? targetRestSeconds,
    String? notes,
  }) => WorkoutSessionExercise(
    id: id,
    sessionId: parent,
    exercise: reference,
    order: order,
    plannedSets: plannedSets,
    targetRepetitions: repetitions,
    targetWeightKg: weight,
    targetLoadType: targetLoadType,
    targetLoadValue: targetLoadValue,
    targetLoadUnit: targetLoadUnit,
    targetLoadBasis: targetLoadBasis,
    targetRestSeconds: targetRestSeconds,
    notes: notes,
  );

  @override
  Future<WorkoutResult<WorkoutSession>> startSession({
    String? templateId,
    String? name,
  }) async {
    if (session?.status == WorkoutSessionStatus.unfinished) {
      return const WorkoutFailure(WorkoutFailureKind.conflict);
    }
    final selected = templateId == null ? null : template;
    session = WorkoutSession(
      id: sessionId,
      ownerId: ownerId,
      sourceTemplateId: templateId,
      name: name ?? selected?.name ?? 'Workout',
      startedAt: now,
      status: WorkoutSessionStatus.unfinished,
    );
    exercises = [
      for (final item
          in selected?.exercises ?? const <WorkoutTemplateExercise>[])
        _entry(
          _id(),
          sessionId,
          item.exercise,
          item.order,
          plannedSets: item.plannedSets,
          repetitions: item.targetRepetitions,
          weight: item.targetWeightKg,
          targetLoadType: item.targetLoadType,
          targetLoadValue: item.targetLoadValue,
          targetLoadUnit: item.targetLoadUnit,
          targetLoadBasis: item.targetLoadBasis,
          targetRestSeconds: item.targetRestSeconds,
          notes: item.notes,
        ),
    ];
    return WorkoutSuccess(session!);
  }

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
  }) async {
    if (failSave) return const WorkoutFailure(WorkoutFailureKind.unavailable);
    final old = session;
    if (old == null || old.status != WorkoutSessionStatus.unfinished) {
      return const WorkoutFailure(WorkoutFailureKind.notFound);
    }
    session = WorkoutSession(
      id: old.id,
      ownerId: old.ownerId,
      sourceTemplateId: old.sourceTemplateId,
      name: name,
      startedAt: old.startedAt,
      status: old.status,
      notes: notes,
    );
    return WorkoutSuccess(session!);
  }

  @override
  Future<WorkoutResult<WorkoutSession>> completeSession(
    String id, {
    int? recordedDurationSeconds,
    WorkoutDurationSource durationSource = WorkoutDurationSource.none,
  }) async {
    final old = session;
    if (old == null || old.status != WorkoutSessionStatus.unfinished) {
      return const WorkoutFailure(WorkoutFailureKind.notFound);
    }
    session = WorkoutSession(
      id: old.id,
      ownerId: old.ownerId,
      sourceTemplateId: old.sourceTemplateId,
      name: old.name,
      startedAt: old.startedAt,
      completedAt: now.add(const Duration(minutes: 40)),
      recordedDurationSeconds: recordedDurationSeconds,
      durationSource: durationSource,
      status: WorkoutSessionStatus.completed,
      notes: old.notes,
    );
    return WorkoutSuccess(session!);
  }

  @override
  Future<WorkoutResult<WorkoutSession>> abandonSession(String id) async {
    final old = session;
    if (old == null || old.status != WorkoutSessionStatus.unfinished) {
      return const WorkoutFailure(WorkoutFailureKind.notFound);
    }
    session = WorkoutSession(
      id: old.id,
      ownerId: old.ownerId,
      sourceTemplateId: old.sourceTemplateId,
      name: old.name,
      startedAt: old.startedAt,
      status: WorkoutSessionStatus.abandoned,
      notes: old.notes,
    );
    return WorkoutSuccess(session!);
  }

  @override
  Future<WorkoutResult<List<WorkoutSessionExercise>>> sessionExercises(
    String id,
  ) async => WorkoutSuccess(exercises);

  @override
  Future<WorkoutResult<WorkoutSessionExercise>> addExercise(
    String id,
    WorkoutSessionExerciseDraft draft,
  ) async {
    if (failSave) return const WorkoutFailure(WorkoutFailureKind.unavailable);
    if (exercises.any(
      (item) => item.exercise.exerciseId == draft.exercise.exerciseId,
    )) {
      return const WorkoutFailure(WorkoutFailureKind.conflict);
    }
    final entry = _entry(
      _id(),
      id,
      draft.exercise,
      exercises.length + 1,
      plannedSets: draft.plannedSets,
      repetitions: draft.targetRepetitions,
      weight: draft.targetWeightKg,
      targetLoadType: draft.targetLoadType,
      targetLoadValue: draft.targetLoadValue,
      targetLoadUnit: draft.targetLoadUnit,
      targetLoadBasis: draft.targetLoadBasis,
      targetRestSeconds: draft.targetRestSeconds,
      notes: draft.notes,
    );
    exercises = [...exercises, entry];
    return WorkoutSuccess(entry);
  }

  @override
  Future<WorkoutResult<void>> removeExercise(
    String id,
    String exerciseId,
  ) async {
    exercises = exercises.where((item) => item.id != exerciseId).toList();
    exercises = [
      for (var i = 0; i < exercises.length; i++)
        _entry(
          exercises[i].id,
          id,
          exercises[i].exercise,
          i + 1,
          plannedSets: exercises[i].plannedSets,
          repetitions: exercises[i].targetRepetitions,
          weight: exercises[i].targetWeightKg,
          targetLoadType: exercises[i].targetLoadType,
          targetLoadValue: exercises[i].targetLoadValue,
          targetLoadUnit: exercises[i].targetLoadUnit,
          targetLoadBasis: exercises[i].targetLoadBasis,
          targetRestSeconds: exercises[i].targetRestSeconds,
          notes: exercises[i].notes,
        ),
    ];
    return const WorkoutSuccess(null);
  }

  @override
  Future<WorkoutResult<List<WorkoutSessionExercise>>> reorderExercises(
    String id,
    List<String> orderedIds,
  ) async {
    exercises = [
      for (var i = 0; i < orderedIds.length; i++)
        ...exercises
            .where((item) => item.id == orderedIds[i])
            .map(
              (item) => _entry(
                item.id,
                id,
                item.exercise,
                i + 1,
                plannedSets: item.plannedSets,
                repetitions: item.targetRepetitions,
                weight: item.targetWeightKg,
                targetLoadType: item.targetLoadType,
                targetLoadValue: item.targetLoadValue,
                targetLoadUnit: item.targetLoadUnit,
                targetLoadBasis: item.targetLoadBasis,
                targetRestSeconds: item.targetRestSeconds,
                notes: item.notes,
              ),
            ),
    ];
    return WorkoutSuccess(exercises);
  }
}

class _SetRepository
    implements WorkoutSetRepository, WorkoutSetBatchRepository {
  Map<String, List<WorkoutSet>> values;
  bool failSave = false;
  bool throwSave = false;
  int next = 300;
  _SetRepository() : values = const {};

  @override
  Future<WorkoutResult<List<WorkoutSet>>> setsForExercises(
    List<String> ids,
  ) async => WorkoutSuccess(
    ids.expand((id) => values[id] ?? const <WorkoutSet>[]).toList(),
  );

  @override
  Future<WorkoutResult<List<WorkoutSet>>> listSets(String id) async =>
      WorkoutSuccess(values[id] ?? const []);

  @override
  Future<WorkoutResult<WorkoutSet>> saveSet(
    String parent,
    WorkoutSetDraft draft,
  ) async {
    if (throwSave) {
      throw StateError('simulated unexpected set save error');
    }
    if (failSave) return const WorkoutFailure(WorkoutFailureKind.unavailable);
    final old = values[parent] ?? const <WorkoutSet>[];
    final existing = old.where((item) => item.id == draft.id).firstOrNull;
    final saved = WorkoutSet(
      id: draft.id ?? '123e4567-e89b-42d3-a456-426614174${(next++).toString()}',
      ownerId: ownerId,
      sessionExerciseId: parent,
      setNumber: existing?.setNumber ?? old.length + 1,
      repetitions: draft.repetitions,
      weightKg: draft.weightKg,
      loadType: draft.loadType,
      loadValue: draft.loadValue,
      loadUnit: draft.loadUnit,
      loadBasis: draft.loadBasis,
      isCompleted: draft.isCompleted,
      notes: draft.notes,
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
    );
    values = {
      ...values,
      parent: [...old.where((item) => item.id != draft.id), saved]
        ..sort((a, b) => a.setNumber.compareTo(b.setNumber)),
    };
    return WorkoutSuccess(saved);
  }

  @override
  Future<WorkoutResult<void>> deleteSet(String id) async {
    for (final entry in values.entries) {
      if (entry.value.any((item) => item.id == id)) {
        final remaining = entry.value.where((item) => item.id != id).toList();
        values = {
          ...values,
          entry.key: [
            for (var i = 0; i < remaining.length; i++)
              WorkoutSet(
                id: remaining[i].id,
                ownerId: ownerId,
                sessionExerciseId: entry.key,
                setNumber: i + 1,
                repetitions: remaining[i].repetitions,
                weightKg: remaining[i].weightKg,
                isCompleted: remaining[i].isCompleted,
                notes: remaining[i].notes,
                createdAt: remaining[i].createdAt,
                updatedAt: now,
              ),
          ],
        };
      }
    }
    return const WorkoutSuccess(null);
  }
}

class _Templates implements WorkoutTemplateRepository {
  _Templates(this.values);
  final List<WorkoutTemplate> values;
  @override
  Future<WorkoutResult<List<WorkoutTemplate>>> listTemplates() async =>
      WorkoutSuccess(values);
  @override
  Future<WorkoutResult<WorkoutTemplate?>> getTemplate(String id) async =>
      WorkoutSuccess(values.where((item) => item.id == id).firstOrNull);
  @override
  Future<WorkoutResult<WorkoutTemplate>> createTemplate(
    WorkoutTemplateDraft draft,
  ) async => throw UnimplementedError();
  @override
  Future<WorkoutResult<WorkoutTemplate>> updateTemplate(
    String id,
    WorkoutTemplateDraft draft,
  ) async => throw UnimplementedError();
  @override
  Future<WorkoutResult<void>> deleteTemplate(String id) async =>
      const WorkoutSuccess(null);
}

WorkoutSessionExercise _fixtureExercise(
  Exercise exercise,
  String id,
  int order,
) => WorkoutSessionExercise(
  id: id,
  sessionId: sessionId,
  exercise: WorkoutExerciseReference(exerciseId: exercise.id, isCustom: false),
  order: order,
  plannedSets: 3,
  targetRepetitions: 8,
  targetWeightKg: 20,
);

Widget _reducedMotionApp(Widget app) => FitTrackMotionScope(
  config: const FitTrackMotionConfig(reducedMotion: true),
  child: app,
);

Future<void> _pumpActive(
  WidgetTester tester, {
  required WorkoutSession session,
  required _SessionRepository sessions,
  required _SetRepository sets,
  required ExerciseRepository exercises,
  Size viewport = const Size(800, 1000),
  DateTime Function()? nowUtc,
  LocalActiveRestTimerStore? restTimerStore,
}) async {
  tester.view.physicalSize = viewport;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    _reducedMotionApp(
      MaterialApp(
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
        ),
        darkTheme: ThemeData.dark(useMaterial3: true),
        home: ActiveWorkoutPage(
          session: session,
          sessionRepository: sessions,
          setRepository: sets,
          exerciseRepository: exercises,
          nowUtc: nowUtc,
          restTimerStore: restTimerStore,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('active workout load failure can retry', (tester) async {
    final repository = const LocalExerciseRepository();
    final entry = _fixtureExercise(
      repository.getAllBuiltInExercises().first,
      exerciseRow1,
      1,
    );
    final sessions = _SessionRepository(session: _session(), exercises: [entry])
      ..failReads = true;
    await _pumpActive(
      tester,
      session: _session(),
      sessions: sessions,
      sets: _SetRepository(),
      exercises: repository,
    );
    expect(find.textContaining('temporarily unavailable'), findsOneWidget);
    sessions.failReads = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.textContaining('3 planned sets complete'), findsOneWidget);
  });

  testWidgets('logs, toggles, edits and deletes sets then completes workout', (
    tester,
  ) async {
    final repository = const LocalExerciseRepository();
    final exercise = repository.getAllBuiltInExercises().first;
    final entry = _fixtureExercise(exercise, exerciseRow1, 1);
    final sessions = _SessionRepository(
      session: _session(),
      exercises: [entry],
    );
    final sets = _SetRepository()
      ..values = {
        exerciseRow1: [
          WorkoutSet(
            id: setId1,
            ownerId: ownerId,
            sessionExerciseId: exerciseRow1,
            setNumber: 1,
            repetitions: 8,
            weightKg: 20,
            isCompleted: false,
            createdAt: now,
            updatedAt: now,
          ),
        ],
      };
    await _pumpActive(
      tester,
      session: _session(),
      sessions: sessions,
      sets: sets,
      exercises: repository,
    );
    expect(find.textContaining(exercise.name), findsOneWidget);
    expect(find.textContaining('Elapsed'), findsOneWidget);
    expect(find.text('Set 1: 20 kg total × 8 reps'), findsOneWidget);
    await tester.ensureVisible(find.textContaining('Set 1:'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Edit set 1'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Weight (kg)'), '25');
    await tester.tap(find.text('Save set'));
    await tester.pumpAndSettle();
    expect(find.text('Set 1: 25 kg total × 8 reps'), findsOneWidget);
    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle();
    expect(find.textContaining('1 of 1 logged sets completed'), findsOneWidget);
    await tester.tap(find.byTooltip('Delete set 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(find.text('No logged sets'), findsNothing);
    await _scrollActiveAndTap(tester, find.byKey(const Key('complete_workout')));
    await tester.tap(find.widgetWithText(FilledButton, 'Complete'));
    await tester.pumpAndSettle();
    expect(find.text('Completed'), findsOneWidget);
    expect(find.byKey(const Key('complete_workout')), findsNothing);
  });

  testWidgets('set save failure retains entered values for retry', (
    tester,
  ) async {
    final repository = const LocalExerciseRepository();
    final exercise = repository.getAllBuiltInExercises().first;
    final entry = _fixtureExercise(exercise, exerciseRow1, 1);
    final sessions = _SessionRepository(
      session: _session(),
      exercises: [entry],
    );
    final sets = _SetRepository()..failSave = true;
    await _pumpActive(
      tester,
      session: _session(),
      sessions: sessions,
      sets: sets,
      exercises: repository,
    );
    await tester.ensureVisible(find.byKey(Key('log_set_${entry.id}')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key('log_set_${entry.id}')));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Weight (kg)'), '-2');
    await tester.enterText(find.widgetWithText(TextField, 'Repetitions'), '0');
    await tester.tap(find.text('Save set'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('positive whole-number repetitions'),
      findsOneWidget,
    );
    expect(sets.values, isEmpty);
    await tester.enterText(
      find.widgetWithText(TextField, 'Weight (kg)'),
      '12.5',
    );
    await tester.enterText(find.widgetWithText(TextField, 'Repetitions'), '6');
    await tester.tap(find.text('Save set'));
    await tester.pumpAndSettle();
    expect(find.textContaining('temporarily unavailable'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.widgetWithText(TextField, 'Weight (kg)'))
          .controller
          ?.text,
      '12.5',
    );
    sets.failSave = false;
    await tester.tap(find.text('Save set'));
    await tester.pumpAndSettle();
    expect(find.text('Set 1: 12.5 kg total × 6 reps'), findsOneWidget);
  });

  testWidgets('adds, reorders and removes exercises in the active session', (
    tester,
  ) async {
    final repository = const LocalExerciseRepository();
    final catalog = repository.getAllBuiltInExercises();
    final first = _fixtureExercise(catalog[0], exerciseRow1, 1);
    final sessions = _SessionRepository(
      session: _session(),
      exercises: [first],
    );
    final sets = _SetRepository();
    await _pumpActive(
      tester,
      session: _session(),
      sessions: sessions,
      sets: sets,
      exercises: repository,
    );
    await tester.tap(find.byKey(const Key('active_add_exercise')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key('active_pick_builtIn_${catalog[1].id}')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.textContaining(catalog[1].name));
    await tester.pumpAndSettle();
    expect(find.textContaining('2. ${catalog[1].name}'), findsOneWidget);
    await tester.tap(find.byTooltip('Move up').last);
    await tester.pumpAndSettle();
    expect(sessions.exercises.first.exercise.exerciseId, catalog[1].id);
    await tester.tap(find.byTooltip('Remove exercise').last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
    await tester.pumpAndSettle();
    expect(sessions.exercises, hasLength(1));
  });

  testWidgets('template management does not expose workout start or resume', (
    tester,
  ) async {
    final catalog = const LocalExerciseRepository().getAllBuiltInExercises();
    final template = WorkoutTemplate(
      id: templateId,
      ownerId: ownerId,
      name: 'Template plan',
      createdAt: now,
      updatedAt: now,
      exercises: [
        WorkoutTemplateExercise(
          id: exerciseRow2,
          templateId: templateId,
          exercise: WorkoutExerciseReference(
            exerciseId: catalog.first.id,
            isCustom: false,
          ),
          order: 1,
          plannedSets: 4,
          targetRepetitions: 10,
          targetWeightKg: 35,
        ),
      ],
    );
    final sessions = _SessionRepository(template: template);
    final sets = _SetRepository();
    await tester.pumpWidget(
      _reducedMotionApp(
        MaterialApp(
          home: Scaffold(
            body: WorkoutRepositoryScope(
              repositories: WorkoutRepositories(
                templates: _Templates([template]),
                sessions: sessions,
                sets: sets,
              ),
              child: const ExerciseRepositoryScope(
                repository: LocalExerciseRepository(),
                child: WorkoutTemplatesPage(onLibraryPressed: _noop),
              ),
            ),
          ),
        ),
      ),
    );
    await _pumpSettleSafe(tester);
    expect(find.byKey(Key('start_template_$templateId')), findsNothing);
    expect(find.text('Start'), findsNothing);
    expect(find.text('Resume'), findsNothing);
    expect(
      find.byKey(Key('edit_workout_template_$templateId')),
      findsOneWidget,
    );
    expect(find.text('Edit'), findsOneWidget);
    expect(find.text('Duplicate'), findsOneWidget);
    expect(find.text('Delete'), findsOneWidget);
  });

  testWidgets('abandon confirmation preserves logged sets and locks editing', (
    tester,
  ) async {
    final repository = const LocalExerciseRepository();
    final entry = _fixtureExercise(
      repository.getAllBuiltInExercises().first,
      exerciseRow1,
      1,
    );
    final sessions = _SessionRepository(
      session: _session(),
      exercises: [entry],
    );
    final sets = _SetRepository();
    await _pumpActive(
      tester,
      session: _session(),
      sessions: sessions,
      sets: sets,
      exercises: repository,
    );
    await _scrollActiveAndTap(tester, find.byKey(const Key('abandon_workout')));
    await tester.tap(find.widgetWithText(FilledButton, 'Abandon'));
    await tester.pumpAndSettle();
    expect(find.text('Abandoned'), findsOneWidget);
    expect(find.byKey(Key('log_set_${entry.id}')), findsNothing);
    expect(sessions.session?.status, WorkoutSessionStatus.abandoned);
  });

  testWidgets('active workout remains scrollable on a narrow screen', (
    tester,
  ) async {
    final repository = const LocalExerciseRepository();
    final entry = _fixtureExercise(
      repository.getAllBuiltInExercises().first,
      exerciseRow1,
      1,
    );
    final sessions = _SessionRepository(
      session: _session(),
      exercises: [entry],
    );
    await _pumpActive(
      tester,
      session: _session(),
      sessions: sessions,
      sets: _SetRepository(),
      exercises: repository,
      viewport: const Size(360, 640),
    );
    expect(find.byType(ActiveWorkoutPage), findsOneWidget);
    expect(tester.takeException(), isNull);
    final completeButton = find.byKey(const Key('complete_workout'));
    final listScrollable = find
        .descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      completeButton,
      200,
      scrollable: listScrollable,
    );
    await tester.pumpAndSettle();
    expect(completeButton, findsOneWidget);
    final buttonRect = tester.getRect(completeButton);
    expect(buttonRect.top, greaterThanOrEqualTo(0));
    expect(buttonRect.bottom, lessThanOrEqualTo(640));
  });

  testWidgets('set editor stacks mass fields in a narrow dialog', (
    tester,
  ) async {
    final repository = const LocalExerciseRepository();
    final entry = _fixtureExercise(
      repository.getAllBuiltInExercises().first,
      exerciseRow1,
      1,
    );
    await _pumpActive(
      tester,
      session: _session(),
      sessions: _SessionRepository(session: _session(), exercises: [entry]),
      sets: _SetRepository(),
      exercises: repository,
      viewport: const Size(320, 800),
    );

    await tester.ensureVisible(find.byKey(Key('log_set_${entry.id}')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key('log_set_${entry.id}')));
    await tester.pumpAndSettle();

    final unit = tester.getRect(find.byKey(const Key('active_set_load_unit')));
    final basis = tester.getRect(
      find.byKey(const Key('active_set_load_basis')),
    );
    expect(unit.bottom, lessThan(basis.top));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'history opens a read-only session detail with ordered exercise data',
    (tester) async {
      final repository = const LocalExerciseRepository();
      final entry = _fixtureExercise(
        repository.getAllBuiltInExercises().first,
        exerciseRow1,
        1,
      );
      final historySession = _session(
        status: WorkoutSessionStatus.completed,
        completedAt: now.add(const Duration(minutes: 40)),
        notes: 'Felt strong',
      );
      final sessions = _SessionRepository(
        session: historySession,
        exercises: [entry],
      );
      final sets = _SetRepository()
        ..values = {
          entry.id: [
            WorkoutSet(
              id: setId1,
              ownerId: ownerId,
              sessionExerciseId: entry.id,
              setNumber: 1,
              repetitions: 8,
              weightKg: 42.5,
              isCompleted: true,
              createdAt: now,
              updatedAt: now,
            ),
          ],
        };
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            darkTheme: AppTheme.dark,
            home: WorkoutHistoryPage(
              sessions: sessions,
              sets: sets,
              exercises: repository,
            ),
          ),
        ),
      );
      await _pumpSettleSafe(tester);
      expect(find.text('Training day'), findsOneWidget);
      expect(
        find.textContaining('1 exercise · 1 completed set · 8 reps'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(Key('history_$sessionId')));
      await _pumpSettleSafe(tester);
      expect(find.text('Workout details'), findsOneWidget);
      expect(
        find.byKey(const Key('completed_workout_heading')),
        findsOneWidget,
      );
      expect(find.text('Exercises'), findsOneWidget);
      expect(find.text('Completed sets'), findsOneWidget);
      expect(find.text('Repetitions'), findsOneWidget);
      expect(find.text('Duration'), findsOneWidget);
      expect(find.text('Not recorded'), findsOneWidget);
      expect(find.textContaining('Felt strong'), findsOneWidget);
      expect(
        find.textContaining(
          '1. ${repository.getAllBuiltInExercises().first.name}',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('8 reps · 42.5 kg total'), findsOneWidget);
      expect(
        find.text('No earlier completed performance for this exact exercise.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('complete_workout')), findsNothing);
    },
  );

  testWidgets(
    'history filters abandoned workouts and presents a clear empty result',
    (tester) async {
      final sessions = _SessionRepository(
        session: _session(
          status: WorkoutSessionStatus.completed,
          completedAt: now.add(const Duration(minutes: 10)),
        ),
      );
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            darkTheme: AppTheme.dark,
            home: WorkoutHistoryPage(
              sessions: sessions,
              sets: _SetRepository(),
              exercises: const LocalExerciseRepository(),
            ),
          ),
        ),
      );
      await _pumpSettleSafe(tester);
      await tester.tap(find.byKey(const Key('history_filter_abandoned')));
      await _pumpSettleSafe(tester);
      expect(find.text('No abandoned workouts in this range.'), findsOneWidget);
      expect(find.byKey(Key('history_$sessionId')), findsNothing);
    },
  );

  testWidgets('history summary wraps at narrow width with enlarged dark text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final sessions = _SessionRepository(
      session: WorkoutSession(
        id: sessionId,
        ownerId: ownerId,
        name: 'Long manually recorded lower body workout',
        startedAt: now,
        completedAt: now.add(const Duration(minutes: 45)),
        isManualLog: true,
        status: WorkoutSessionStatus.completed,
      ),
    );
    await tester.pumpWidget(
      _reducedMotionApp(
        MaterialApp(
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          themeMode: ThemeMode.dark,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: WorkoutHistoryPage(
            sessions: sessions,
            sets: _SetRepository(),
            exercises: const LocalExerciseRepository(),
          ),
        ),
      ),
    );
    await _pumpSettleSafe(tester);

    await _scrollHistoryUntilBuilt(
      tester,
      find.byKey(Key('history_$sessionId')),
    );
    expect(find.byKey(Key('history_$sessionId')), findsOneWidget);
    expect(
      find.text('Long manually recorded lower body workout'),
      findsOneWidget,
    );
    expect(find.textContaining('Manually logged'), findsOneWidget);
    expect(find.textContaining('Duration not recorded'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'deleted custom manual strength log preserves historical session name and provenance',
    (tester) async {
      final deletedCustomRef = WorkoutExerciseReference(
        exerciseId: '223e4567-e89b-42d3-a456-426614174777',
        isCustom: true,
        ownerUserId: ownerId,
      );
      final entry = WorkoutSessionExercise(
        id: exerciseRow1,
        sessionId: sessionId,
        exercise: deletedCustomRef,
        order: 1,
        plannedSets: 1,
      );
      final sessions = _SessionRepository(
        session: WorkoutSession(
          id: sessionId,
          ownerId: ownerId,
          name: 'Legacy Kettlebell Press',
          startedAt: now,
          completedAt: now.add(const Duration(minutes: 20)),
          isManualLog: true,
          status: WorkoutSessionStatus.completed,
        ),
        exercises: [entry],
      );
      final sets = _SetRepository()
        ..values = {
          entry.id: [
            WorkoutSet(
              id: setId1,
              ownerId: ownerId,
              sessionExerciseId: entry.id,
              setNumber: 1,
              repetitions: 10,
              weightKg: 24,
              isCompleted: true,
              createdAt: now,
              updatedAt: now,
            ),
          ],
        };

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            darkTheme: AppTheme.dark,
            home: WorkoutHistoryPage(
              sessions: sessions,
              sets: sets,
              exercises: const LocalExerciseRepository(),
            ),
          ),
        ),
      );
      await _pumpSettleSafe(tester);

      await tester.tap(find.byKey(Key('history_$sessionId')));
      await _pumpSettleSafe(tester);

      expect(find.text('1. Legacy Kettlebell Press'), findsOneWidget);
      expect(find.text('Custom'), findsOneWidget);
      expect(
        find.text(
          'This custom exercise was removed from the Library. Logged workout data and name are preserved.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Unavailable custom exercise'), findsNothing);
      expect(find.textContaining('10 reps · 24 kg total'), findsOneWidget);
    },
  );

  testWidgets(
    'active workout seeds catalog defaults, supports lb/per-hand canonical preview, non-mass loads, and bodyweight',
    (tester) async {
      const repository = LocalExerciseRepository();
      final dumbbell = repository.getAllBuiltInExercises().firstWhere(
        (item) => item.id == 'incline_dumbbell_chest_press',
      );
      final unspecified = repository.getAllBuiltInExercises().firstWhere(
        (item) => item.id == 'cable_chest_fly',
      );
      final dbEntry = WorkoutSessionExercise(
        id: exerciseRow1,
        sessionId: sessionId,
        exercise: WorkoutExerciseReference(
          exerciseId: dumbbell.id,
          isCustom: false,
        ),
        order: 1,
      );
      final cableEntry = WorkoutSessionExercise(
        id: exerciseRow2,
        sessionId: sessionId,
        exercise: WorkoutExerciseReference(
          exerciseId: unspecified.id,
          isCustom: false,
        ),
        order: 2,
      );
      final sessions = _SessionRepository(
        session: _session(),
        exercises: [dbEntry, cableEntry],
      );
      final sets = _SetRepository();

      await _pumpActive(
        tester,
        session: _session(),
        sessions: sessions,
        sets: sets,
        exercises: repository,
      );

      // Dumbbell exercise uses explicit catalog per-hand default and supports lb preview.
      await tester.ensureVisible(find.byKey(Key('log_set_${dbEntry.id}')));
      await tester.tap(find.byKey(Key('log_set_${dbEntry.id}')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<DropdownButtonFormField<WorkoutLoadBasis>>(
              find.byKey(const Key('active_set_load_basis')),
            )
            .initialValue,
        WorkoutLoadBasis.perHand,
      );
      await tester.tap(find.byKey(const Key('active_set_load_unit')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('lb').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('active_set_load_value')),
        '25',
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Canonical total external mass: 22.68 kg'),
        findsOneWidget,
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Repetitions'),
        '10',
      );
      await tester.tap(find.text('Save set'));
      await tester.pumpAndSettle();
      expect(
        find.text('Set 1: 25 lb per hand (22.68 kg total) × 10 reps'),
        findsOneWidget,
      );

      // Unspecified cable exercise does NOT infer a mass basis from its name.
      await tester.ensureVisible(find.byKey(Key('log_set_${cableEntry.id}')));
      await tester.tap(find.byKey(Key('log_set_${cableEntry.id}')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<DropdownButtonFormField<WorkoutLoadBasis>>(
              find.byKey(const Key('active_set_load_basis')),
            )
            .initialValue,
        isNull,
      );

      // Switch to Plate count (no kg stored).
      await tester.tap(find.byKey(const Key('active_set_load_type')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Plate count').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('active_set_load_value')),
        '4',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Repetitions'),
        '12',
      );
      await tester.tap(find.text('Save set'));
      await tester.pumpAndSettle();
      expect(find.text('Set 1: 4 plates × 12 reps'), findsOneWidget);
      expect(sets.values[cableEntry.id]!.single.weightKg, isNull);
    },
  );

  testWidgets(
    'active workout supports resistance level and bodyweight sets without fabricated kg',
    (tester) async {
      const repository = LocalExerciseRepository();
      final pushUp = repository.getAllBuiltInExercises().firstWhere(
        (item) => item.id == 'push_up',
      );
      final cable = repository.getAllBuiltInExercises().firstWhere(
        (item) => item.id == 'cable_chest_fly',
      );
      final bwEntry = WorkoutSessionExercise(
        id: exerciseRow1,
        sessionId: sessionId,
        exercise: WorkoutExerciseReference(
          exerciseId: pushUp.id,
          isCustom: false,
        ),
        order: 1,
      );
      final lvlEntry = WorkoutSessionExercise(
        id: exerciseRow2,
        sessionId: sessionId,
        exercise: WorkoutExerciseReference(
          exerciseId: cable.id,
          isCustom: false,
        ),
        order: 2,
      );
      final sessions = _SessionRepository(
        session: _session(),
        exercises: [bwEntry, lvlEntry],
      );
      final sets = _SetRepository();

      await _pumpActive(
        tester,
        session: _session(),
        sessions: sessions,
        sets: sets,
        exercises: repository,
      );

      // Push-Up defaults to bodyweight with no external mass.
      await tester.ensureVisible(find.byKey(Key('log_set_${bwEntry.id}')));
      await tester.tap(find.byKey(Key('log_set_${bwEntry.id}')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('active_set_load_bodyweight_note')),
        findsOneWidget,
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Repetitions'),
        '15',
      );
      await tester.tap(find.text('Save set'));
      await tester.pumpAndSettle();
      expect(find.text('Set 1: Bodyweight × 15 reps'), findsOneWidget);
      expect(sets.values[bwEntry.id]!.single.weightKg, isNull);

      // Resistance level stores level only with null weightKg.
      await tester.ensureVisible(find.byKey(Key('log_set_${lvlEntry.id}')));
      await tester.tap(find.byKey(Key('log_set_${lvlEntry.id}')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('active_set_load_type')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Resistance level').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('active_set_load_value')),
        '7',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Repetitions'),
        '10',
      );
      await tester.tap(find.text('Save set'));
      await tester.pumpAndSettle();
      expect(find.text('Set 1: Level 7 × 10 reps'), findsOneWidget);
      expect(sets.values[lvlEntry.id]!.single.weightKg, isNull);
    },
  );

  testWidgets(
    'active workout blocks silent relabeling of legacy_unspecified sets on toggle',
    (tester) async {
      const repository = LocalExerciseRepository();
      final exercise = repository.getAllBuiltInExercises().first;
      final entry = _fixtureExercise(exercise, exerciseRow1, 1);
      final legacySet = WorkoutSet.fromJson({
        'id': setId1,
        'owner_user_id': ownerId,
        'session_exercise_id': exerciseRow1,
        'set_number': 1,
        'repetitions': 8,
        'weight_kg': 30,
        'is_completed': false,
        'created_at': now.toIso8601String(),
        'updated_at': now.toIso8601String(),
      });
      final sessions = _SessionRepository(
        session: _session(),
        exercises: [entry],
      );
      final sets = _SetRepository()
        ..values = {
          exerciseRow1: [legacySet],
        };

      await _pumpActive(
        tester,
        session: _session(),
        sessions: sessions,
        sets: sets,
        exercises: repository,
      );
      expect(
        find.text('Set 1: 30 kg (legacy unspecified) × 8 reps'),
        findsOneWidget,
      );
      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('select Total or Per hand before updating'),
        findsOneWidget,
      );
      expect(
        sets.values[exerciseRow1]!.single.loadBasis,
        WorkoutLoadBasis.legacyUnspecified,
      );
    },
  );

  testWidgets(
    'history distinguishes active-timer, user-entered, estimated, and legacy durations plus legacy and non-mass loads',
    (tester) async {
      const repository = LocalExerciseRepository();
      final exercise = repository.getAllBuiltInExercises().first;
      final entry = WorkoutSessionExercise(
        id: exerciseRow1,
        sessionId: sessionId,
        exercise: WorkoutExerciseReference(
          exerciseId: exercise.id,
          isCustom: false,
        ),
        order: 1,
        plannedSets: 3,
      );
      final legacySession = WorkoutSession.fromJson({
        'id': sessionId,
        'owner_user_id': ownerId,
        'workout_name': 'Legacy History Day',
        'started_at': now.toIso8601String(),
        'completed_at': now.add(const Duration(minutes: 45)).toIso8601String(),
        'recorded_duration_seconds': 2700,
        'is_manual_log': false,
        'status': 'completed',
      });
      final sessions = _SessionRepository(
        session: legacySession,
        exercises: [entry],
      );
      final sets = _SetRepository()
        ..values = {
          exerciseRow1: [
            WorkoutSet.fromJson({
              'id': setId1,
              'owner_user_id': ownerId,
              'session_exercise_id': exerciseRow1,
              'set_number': 1,
              'repetitions': 8,
              'weight_kg': 40,
              'is_completed': true,
              'created_at': now.toIso8601String(),
              'updated_at': now.toIso8601String(),
            }),
            WorkoutSet(
              id: setId2,
              ownerId: ownerId,
              sessionExerciseId: exerciseRow1,
              setNumber: 2,
              repetitions: 12,
              loadType: WorkoutLoadType.plateCount,
              loadValue: 3,
              loadUnit: WorkoutLoadUnit.plate,
              loadBasis: WorkoutLoadBasis.notApplicable,
              isCompleted: true,
              createdAt: now,
              updatedAt: now,
            ),
          ],
        };

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: WorkoutHistoryPage(
              sessions: sessions,
              sets: sets,
              exercises: repository,
            ),
          ),
        ),
      );
      await _pumpSettleSafe(tester);

      expect(find.textContaining('Legacy (unspecified) 45m'), findsOneWidget);
      await tester.tap(find.byKey(Key('history_$sessionId')));
      await _pumpSettleSafe(tester);
      expect(find.text('Legacy duration'), findsOneWidget);
      expect(find.text('45m'), findsOneWidget);
      expect(
        find.textContaining('8 reps · 40 kg (legacy unspecified)'),
        findsOneWidget,
      );
      expect(find.textContaining('12 reps · 3 plates'), findsOneWidget);
    },
  );

  testWidgets(
    'workout details ignores late custom exercise completion after disposal',
    (tester) async {
      final customCompleter =
          Completer<ExerciseRepositoryResult<List<Exercise>>>();
      final exercises = _PendingCustomExerciseRepository(customCompleter);
      final customRef = WorkoutExerciseReference(
        exerciseId: '223e4567-e89b-42d3-a456-426614174778',
        isCustom: true,
        ownerUserId: ownerId,
      );
      final entry = WorkoutSessionExercise(
        id: exerciseRow1,
        sessionId: sessionId,
        exercise: customRef,
        order: 1,
        plannedSets: 1,
      );
      final sessions = _SessionRepository(
        session: _session(
          status: WorkoutSessionStatus.completed,
          completedAt: now.add(const Duration(minutes: 30)),
        ),
        exercises: [entry],
      );
      final sets = _SetRepository()
        ..values = {
          entry.id: [
            WorkoutSet(
              id: setId1,
              ownerId: ownerId,
              sessionExerciseId: entry.id,
              setNumber: 1,
              repetitions: 8,
              weightKg: 20,
              isCompleted: true,
              createdAt: now,
              updatedAt: now,
            ),
          ],
        };

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: WorkoutSessionDetailsPage(
              sessionId: sessionId,
              sessions: sessions,
              sets: sets,
              exercises: exercises,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(exercises.requested, isTrue);

      await tester.pumpWidget(const SizedBox.shrink());
      customCompleter.complete(const ExerciseRepositorySuccess([]));
      await _pumpSettleSafe(tester);

      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'set editor clears saving state and preserves values when saveSet throws unexpectedly',
    (tester) async {
      const repository = LocalExerciseRepository();
      final exercise = repository.getAllBuiltInExercises().first;
      final entry = _fixtureExercise(exercise, exerciseRow1, 1);
      final sets = _SetRepository()..throwSave = true;

      await _pumpActive(
        tester,
        session: _session(),
        sessions: _SessionRepository(session: _session(), exercises: [entry]),
        sets: sets,
        exercises: repository,
      );

      await tester.ensureVisible(find.byKey(Key('log_set_${entry.id}')));
      await tester.tap(find.byKey(Key('log_set_${entry.id}')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextField, 'Weight (kg)'),
        '40',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Repetitions'),
        '8',
      );
      await tester.tap(find.text('Save set'));
      await tester.pumpAndSettle();

      expect(
        find.text('Workout service is temporarily unavailable. Please retry.'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Save set'))
            .onPressed,
        isNotNull,
      );
      expect(
        tester
            .widget<TextField>(find.widgetWithText(TextField, 'Weight (kg)'))
            .controller
            ?.text,
        '40',
      );
    },
  );

  testWidgets(
    'completing a set starts rest timer using template override, supports adjust/pause/resume/reset/skip and lifecycle resume',
    (tester) async {
      const repository = LocalExerciseRepository();
      final bench = repository.getAllBuiltInExercises().firstWhere(
        (e) => e.id == 'barbell_bench_press',
      );
      final entry = WorkoutSessionExercise(
        id: exerciseRow1,
        sessionId: sessionId,
        exercise: WorkoutExerciseReference(
          exerciseId: bench.id,
          isCustom: false,
        ),
        order: 1,
        plannedSets: 3,
        targetRepetitions: 8,
        targetWeightKg: 60,
        targetRestSeconds: 150,
      );
      final sessions = _SessionRepository(
        session: _session(),
        exercises: [entry],
      );
      final sets = _SetRepository()
        ..values = {
          exerciseRow1: [
            WorkoutSet(
              id: setId1,
              ownerId: ownerId,
              sessionExerciseId: exerciseRow1,
              setNumber: 1,
              repetitions: 8,
              weightKg: 60,
              isCompleted: false,
              createdAt: now,
              updatedAt: now,
            ),
          ],
        };
      var clock = DateTime.utc(2027, 1, 1, 10, 0, 0);

      await _pumpActive(
        tester,
        session: _session(),
        sessions: sessions,
        sets: sets,
        exercises: repository,
        nowUtc: () => clock,
      );

      // Initially hidden; exercise card displays template override rest.
      expect(find.byKey(const Key('active_rest_timer_card')), findsNothing);
      expect(find.textContaining('Rest 2m 30s (template)'), findsOneWidget);

      // Complete Set 1 -> rest timer starts at 2:30 (150s override, not 120s default).
      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('active_rest_timer_card')), findsOneWidget);
      expect(find.text('2:30'), findsOneWidget);
      expect(find.textContaining('Template rest · 2m 30s'), findsOneWidget);
      // Elapsed workout stopwatch remains independent and visible.
      expect(find.textContaining('Elapsed'), findsOneWidget);

      // Temporary +15s adjustment does not mutate saved override.
      await tester.tap(find.byKey(const Key('rest_timer_plus_15')));
      await tester.pumpAndSettle();
      expect(find.text('2:45'), findsOneWidget);
      expect(
        find.textContaining('Adjusted for this rest · Template rest stays 2m 30s'),
        findsOneWidget,
      );
      expect(entry.targetRestSeconds, 150);

      // Pause & resume.
      await tester.tap(find.byKey(const Key('rest_timer_pause_resume')));
      await tester.pumpAndSettle();
      expect(find.text('Rest paused'), findsOneWidget);
      expect(find.text('Resume'), findsOneWidget);

      await tester.tap(find.byKey(const Key('rest_timer_pause_resume')));
      await tester.pumpAndSettle();
      expect(find.text('Resting'), findsOneWidget);

      // Simulate app backgrounding for 45 seconds and resuming.
      clock = clock.add(const Duration(seconds: 45));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('2:00'), findsOneWidget);

      // Reset returns to original configured 2:30.
      await tester.tap(find.byKey(const Key('rest_timer_reset')));
      await tester.pumpAndSettle();
      expect(find.text('2:30'), findsOneWidget);

      // Skip dismisses timer without altering completed sets.
      await tester.tap(find.byKey(const Key('rest_timer_skip')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('active_rest_timer_card')), findsNothing);
      expect(sets.values[exerciseRow1]!.single.isCompleted, isTrue);
    },
  );

  testWidgets(
    'active workout add-exercise flow opens searchable picker and allows inspecting exercise details before selecting',
    (tester) async {
      const repository = LocalExerciseRepository();
      final bench = repository.getAllBuiltInExercises().firstWhere(
        (e) => e.id == 'barbell_bench_press',
      );
      final entry = _fixtureExercise(bench, exerciseRow1, 1);
      final sessions = _SessionRepository(
        session: _session(),
        exercises: [entry],
      );

      await _pumpActive(
        tester,
        session: _session(),
        sessions: sessions,
        sets: _SetRepository(),
        exercises: repository,
      );

      await tester.tap(find.byKey(const Key('active_add_exercise')));
      await tester.pumpAndSettle();

      // Search for Front Plank and inspect its details before adding it.
      await tester.enterText(
        find.byKey(const Key('active_exercise_search')),
        'Front Plank',
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const Key('active_pick_details_builtIn_front_plank')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Exercise details'), findsOneWidget);
      expect(find.text('Front Plank'), findsOneWidget);
      expect(find.byKey(const Key('exercise_safety_tips_section')), findsOneWidget);

      // Return to picker and select Front Plank.
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('active_pick_builtIn_front_plank')));
      await tester.pumpAndSettle();

      expect(
        sessions.exercises.any((e) => e.exercise.exerciseId == 'front_plank'),
        isTrue,
      );
    },
  );
}

class _PendingCustomExerciseRepository extends LocalExerciseRepository {
  _PendingCustomExerciseRepository(this._pending);

  final Completer<ExerciseRepositoryResult<List<Exercise>>> _pending;
  bool requested = false;

  @override
  Future<ExerciseRepositoryResult<List<Exercise>>> getCustomExercises() {
    requested = true;
    return _pending.future;
  }
}

Finder _historyScrollable(WidgetTester tester) {
  final scrollables = find.descendant(
    of: find.byKey(const Key('workout_history_list')),
    matching: find.byType(Scrollable),
  );
  var selectedIndex = 0;
  var largestViewport = -1.0;
  for (var index = 0; index < scrollables.evaluate().length; index++) {
    final height = tester.getSize(scrollables.at(index)).height;
    if (height > largestViewport) {
      largestViewport = height;
      selectedIndex = index;
    }
  }
  return scrollables.at(selectedIndex);
}

Future<void> _scrollHistoryUntilBuilt(
  WidgetTester tester,
  Finder target,
) async {
  final position = tester
      .state<ScrollableState>(_historyScrollable(tester))
      .position;
  while (target.evaluate().isEmpty &&
      position.pixels < position.maxScrollExtent) {
    position.jumpTo(
      (position.pixels + position.viewportDimension * 0.1).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      ),
    );
    await _pumpSettleSafe(tester);
  }
  expect(target, findsOneWidget);
  await tester.ensureVisible(target);
  await _pumpSettleSafe(tester);
}

void _noop() {}

Future<void> _scrollActiveAndTap(WidgetTester tester, Finder target) async {
  final scrollable = find
      .descendant(
        of: find.byType(ListView),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Scrollable &&
              widget.axisDirection == AxisDirection.down,
        ),
      )
      .first;
  if (target.evaluate().isEmpty) {
    final position = tester.state<ScrollableState>(scrollable).position;
    position.jumpTo(position.minScrollExtent);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(target, 200, scrollable: scrollable);
    await tester.pumpAndSettle();
  }
  expect(target, findsOneWidget);
  await Scrollable.ensureVisible(tester.element(target), alignment: 0.5);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _pumpSettleSafe(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 850));
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump();
}
