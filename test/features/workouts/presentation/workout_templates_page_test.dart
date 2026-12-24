import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/core/constants/app_spacing.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/workouts/data/custom_exercise_gateway.dart';
import 'package:fittrack/features/workouts/data/exercise_repository.dart';
import 'package:fittrack/features/workouts/domain/exercise.dart';
import 'package:fittrack/features/workouts/domain/exercise_repository.dart';
import 'package:fittrack/features/workouts/domain/workout_models.dart';
import 'package:fittrack/features/workouts/domain/workout_repositories.dart';
import 'package:fittrack/features/workouts/presentation/exercise_repository_scope.dart';
import 'package:fittrack/features/workouts/presentation/workout_repository_scope.dart';
import 'package:fittrack/features/workouts/presentation/workouts_page.dart';
import 'package:fittrack/features/workouts/presentation/workout_templates_page.dart';
import 'package:fittrack/shared/widgets/app_action_button.dart';
import 'package:fittrack/shared/widgets/section_header.dart';
import 'package:fittrack/shared/widgets/timeline_row.dart';

const ownerId = '123e4567-e89b-42d3-a456-426614174000';
const templateKey = '123e4567-e89b-42d3-a456-426614174010';
const exerciseKey = '123e4567-e89b-42d3-a456-426614174011';
final created = DateTime.utc(2026, 12, 8);

class _TemplateRepository implements WorkoutTemplateRepository {
  List<WorkoutTemplate> values = [];
  bool failList = false;
  WorkoutFailureKind? failSave;
  int createCount = 100;

  WorkoutTemplate _map(
    WorkoutTemplateDraft draft,
    String id, {
    WorkoutTemplate? old,
  }) {
    return WorkoutTemplate(
      id: id,
      ownerId: ownerId,
      name: draft.name,
      description: draft.description,
      exercises: [
        for (var i = 0; i < draft.exercises.length; i++)
          WorkoutTemplateExercise(
            id: '123e4567-e89b-42d3-a456-42661417${id.substring(id.length - 3)}${i + 1}',
            templateId: id,
            exercise: draft.exercises[i].exercise,
            order: draft.exercises[i].order,
            plannedSets: draft.exercises[i].plannedSets,
            targetRepetitions: draft.exercises[i].targetRepetitions,
            targetWeightKg: draft.exercises[i].targetWeightKg,
            targetLoadType: draft.exercises[i].targetLoadType,
            targetLoadValue: draft.exercises[i].targetLoadValue,
            targetLoadUnit: draft.exercises[i].targetLoadUnit,
            targetLoadBasis: draft.exercises[i].targetLoadBasis,
            notes: draft.exercises[i].notes,
          ),
      ],
      createdAt: old?.createdAt ?? created,
      updatedAt: created,
    );
  }

  @override
  Future<WorkoutResult<List<WorkoutTemplate>>> listTemplates() async => failList
      ? const WorkoutFailure(WorkoutFailureKind.unavailable)
      : WorkoutSuccess(values);

  @override
  Future<WorkoutResult<WorkoutTemplate?>> getTemplate(String id) async =>
      WorkoutSuccess(values.where((item) => item.id == id).firstOrNull);

  @override
  Future<WorkoutResult<WorkoutTemplate>> createTemplate(
    WorkoutTemplateDraft draft,
  ) async {
    if (failSave case final kind?) return WorkoutFailure(kind);
    final id =
        '123e4567-e89b-42d3-a456-426614174${(createCount++).toString().padLeft(3, '0')}';
    final value = _map(draft, id);
    values = [...values, value];
    return WorkoutSuccess(value);
  }

  @override
  Future<WorkoutResult<WorkoutTemplate>> updateTemplate(
    String id,
    WorkoutTemplateDraft draft,
  ) async {
    if (failSave case final kind?) return WorkoutFailure(kind);
    final index = values.indexWhere((item) => item.id == id);
    if (index < 0) return const WorkoutFailure(WorkoutFailureKind.notFound);
    final value = _map(draft, id, old: values[index]);
    values = [...values]..[index] = value;
    return WorkoutSuccess(value);
  }

  @override
  Future<WorkoutResult<void>> deleteTemplate(String id) async {
    values = values.where((item) => item.id != id).toList();
    return const WorkoutSuccess(null);
  }
}

class _ManualSessionRepository
    implements WorkoutSessionRepository, WorkoutHistoryRepository {
  bool failBatch = false;
  WorkoutManualTemplateDraft? lastBatch;
  final saved = <WorkoutSession>[];

  @override
  Future<WorkoutResult<WorkoutSession>> logManualTemplate(
    WorkoutManualTemplateDraft draft,
  ) async {
    lastBatch = draft;
    if (failBatch) return const WorkoutFailure(WorkoutFailureKind.unavailable);
    final now = DateTime.utc(2026, 12, 15, 10);
    final session = WorkoutSession(
      id: '123e4567-e89b-42d3-a456-426614174099',
      ownerId: ownerId,
      sourceTemplateId: draft.templateId,
      name: 'Chest and Biceps',
      startedAt: now,
      completedAt: now,
      recordedDurationSeconds: draft.recordedDurationSeconds,
      durationSource: draft.durationSource,
      isManualLog: true,
      status: WorkoutSessionStatus.completed,
    );
    saved.add(session);
    return WorkoutSuccess(session);
  }

  @override
  Future<WorkoutResult<List<WorkoutSession>>> history({
    WorkoutSessionStatus? status,
    DateTime? from,
    DateTime? through,
    WorkoutSession? before,
    int limit = 20,
  }) async => WorkoutSuccess(saved.take(limit).toList());

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

WorkoutTemplate _seed(Exercise exercise) => WorkoutTemplate(
  id: templateKey,
  ownerId: ownerId,
  name: 'Upper body',
  createdAt: created,
  updatedAt: created,
  exercises: [
    WorkoutTemplateExercise(
      id: exerciseKey,
      templateId: templateKey,
      exercise: WorkoutExerciseReference(
        exerciseId: exercise.id,
        isCustom: false,
      ),
      order: 1,
      plannedSets: 3,
      targetRepetitions: 8,
    ),
  ],
);

Widget _reducedMotionApp(Widget app) => FitTrackMotionScope(
  config: const FitTrackMotionConfig(reducedMotion: true),
  child: app,
);

Future<void> _pump(
  WidgetTester tester,
  _TemplateRepository repository, {
  _ManualSessionRepository? sessions,
  ExerciseRepository? exercises,
  double textScale = 1,
}) async {
  await tester.pumpWidget(
    _reducedMotionApp(
      MaterialApp(
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(
          body: WorkoutRepositoryScope(
            repositories: WorkoutRepositories(
              templates: repository,
              sessions: sessions,
            ),
            child: ExerciseRepositoryScope(
              repository: exercises ?? const LocalExerciseRepository(),
              child: const WorkoutsPage(),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _openTemplates(WidgetTester tester) async {
  await tester.tap(find.text('Templates').first);
  await tester.pumpAndSettle();
}

Future<void> _dismissKeyboard(WidgetTester tester) async {
  tester.testTextInput.hide();
  await tester.pumpAndSettle();
}

Finder _editorScrollable(WidgetTester tester) {
  final scrollables = find.descendant(
    of: find.byKey(const Key('workout_template_editor_scroll')),
    matching: find.byType(Scrollable),
  );
  var largestViewport = -1.0;
  var selectedIndex = 0;
  for (var index = 0; index < scrollables.evaluate().length; index++) {
    final viewportHeight = tester.getSize(scrollables.at(index)).height;
    if (viewportHeight > largestViewport) {
      largestViewport = viewportHeight;
      selectedIndex = index;
    }
  }
  return scrollables.at(selectedIndex);
}

Future<void> _scrollEditorUntilBuilt(WidgetTester tester, Finder target) async {
  final position = tester
      .state<ScrollableState>(_editorScrollable(tester))
      .position;
  while (target.evaluate().isEmpty &&
      position.pixels < position.maxScrollExtent) {
    final next = position.pixels + position.viewportDimension * 0.1;
    position.jumpTo(
      next.clamp(position.minScrollExtent, position.maxScrollExtent),
    );
    await tester.pumpAndSettle();
  }
  expect(target, findsOneWidget);
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
}

Future<void> _scrollEditorToEnd(WidgetTester tester) async {
  final position = tester
      .state<ScrollableState>(_editorScrollable(tester))
      .position;
  expect(position.maxScrollExtent, greaterThan(0));
  position.jumpTo(position.maxScrollExtent);
  await tester.pumpAndSettle();
}

Future<void> _scrollEditorToStart(WidgetTester tester) async {
  final position = tester
      .state<ScrollableState>(_editorScrollable(tester))
      .position;
  position.jumpTo(position.minScrollExtent);
  await tester.pumpAndSettle();
}

Finder _templatesScrollable() => find.descendant(
  of: find.byKey(const Key('workout_templates_scroll')),
  matching: find.byType(Scrollable),
);

Future<void> _scrollTemplatesAndTap(WidgetTester tester, Finder target) async {
  final scrollable = _templatesScrollable();
  expect(scrollable, findsOneWidget);
  if (target.evaluate().isEmpty) {
    await tester.scrollUntilVisible(target, 200, scrollable: scrollable);
    await tester.pumpAndSettle();
  }
  expect(target, findsOneWidget);
  await Scrollable.ensureVisible(tester.element(target), alignment: 0.5);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('template header and editor adapt to narrow large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final library = const LocalExerciseRepository();
    final repository = _TemplateRepository()
      ..values = [_seed(library.getAllBuiltInExercises().first)];
    await _pump(tester, repository, textScale: 2);
    await _openTemplates(tester);

    expect(find.byKey(const Key('workout_section_switcher')), findsOneWidget);
    expect(find.byKey(const Key('workout_templates_heading')), findsOneWidget);
    expect(find.byKey(const Key('templates_back_to_library')), findsNothing);
    expect(find.byKey(const Key('templates_open_logging')), findsNothing);
    expect(find.byKey(const Key('create_workout_template')), findsOneWidget);
    expect(
      find.text(
        'Create and organize reusable workout plans so you can log routines faster.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('live session'), findsNothing);
    final headerRect = tester.getRect(
      find.byKey(const Key('workout_templates_heading')),
    );
    final titleRect = tester.getRect(find.text('Workout Templates'));
    final createRect = tester.getRect(
      find.byKey(const Key('create_workout_template')),
    );
    expect(createRect.top, greaterThanOrEqualTo(titleRect.bottom));
    expect(createRect.left, closeTo(headerRect.left, 0.01));
    expect(createRect.height, greaterThanOrEqualTo(48));
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const Key('create_workout_template')));
    await tester.pumpAndSettle();
    expect(find.byType(WorkoutTemplateEditorPage), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Template name'),
      'Narrow screen plan',
    );
    await _dismissKeyboard(tester);
    final addExercise = find.byKey(const Key('add_template_exercise'));
    await _scrollEditorUntilBuilt(tester, addExercise);
    await tester.tap(addExercise);
    await tester.pumpAndSettle();
    final exercise = library.getAllBuiltInExercises().first;
    await tester.tap(find.byKey(Key('pick_builtIn_${exercise.id}')));
    await tester.pumpAndSettle();
    await _scrollEditorUntilBuilt(tester, find.text('Exercise plan'));
    expect(find.text('Exercise plan'), findsOneWidget);
    final firstExerciseCard = find.byKey(
      const Key('template_editor_exercise_card_0'),
    );
    await _scrollEditorUntilBuilt(tester, firstExerciseCard);
    expect(
      find.descendant(
        of: firstExerciseCard,
        matching: find.textContaining('Built-in exercise'),
      ),
      findsOneWidget,
    );
    await _scrollEditorUntilBuilt(
      tester,
      find.byKey(const Key('template_remove_0')),
    );
    expect(find.byTooltip('Remove exercise'), findsOneWidget);
    await _scrollEditorUntilBuilt(
      tester,
      find.byKey(const Key('save_workout_template')),
    );
    expect(find.byKey(const Key('save_workout_template')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'template list has useful empty state and returns to the library',
    (tester) async {
      final repository = _TemplateRepository();
      await _pump(tester, repository);
      expect(find.byKey(const Key('exercise_library_heading')), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('exercise_search_field')),
        'preserved query',
      );
      await tester.tap(find.byKey(const Key('exercise_category_chest')));
      await tester.pumpAndSettle();
      await _openTemplates(tester);
      expect(find.text('No workout templates yet.'), findsOneWidget);
      final switcher = find.byKey(const Key('workout_section_switcher'));
      expect(switcher, findsOneWidget);
      expect(find.byKey(const Key('templates_back_to_library')), findsNothing);
      await tester.tap(
        find.descendant(of: switcher, matching: find.text('Library')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('exercise_search_field')), findsOneWidget);
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('exercise_search_field')))
            .controller
            ?.text,
        'preserved query',
      );
      expect(
        tester
            .widget<FilterChip>(
              find.byKey(const Key('exercise_category_chest')),
            )
            .selected,
        isTrue,
      );
    },
  );

  testWidgets('template loading errors offer retry and recover', (
    tester,
  ) async {
    final repository = _TemplateRepository()..failList = true;
    await _pump(tester, repository);
    await _openTemplates(tester);
    expect(find.textContaining('temporarily unavailable'), findsOneWidget);
    repository.failList = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('No workout templates yet.'), findsOneWidget);
  });

  testWidgets(
    'creates template using a built-in exercise and kilogram target',
    (tester) async {
      final repository = _TemplateRepository();
      final library = const LocalExerciseRepository();
      final chosen = library.getAllBuiltInExercises().first;
      await _pump(tester, repository);
      await _openTemplates(tester);
      await tester.tap(find.byKey(const Key('create_workout_template')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Template name'),
        'Morning plan',
      );
      await tester.tap(find.byKey(const Key('add_template_exercise')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('pick_builtIn_${chosen.id}')));
      await tester.pumpAndSettle();
      await _scrollEditorUntilBuilt(tester, find.textContaining(chosen.name));
      expect(find.textContaining(chosen.name), findsOneWidget);
      expect(find.text('Planned configuration'), findsOneWidget);
      await tester.ensureVisible(
        find.widgetWithText(TextField, 'Planned sets *'),
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Planned sets *'),
        '3',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Target reps'),
        '8',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Target weight (kg, optional)'),
        '25.5',
      );
      await _dismissKeyboard(tester);
      expect(find.text('Create template'), findsOneWidget);
      await _scrollEditorToEnd(tester);
      await tester.tap(find.byKey(const Key('save_workout_template')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('template_form_error')), findsNothing);
      expect(repository.values, hasLength(1));
      expect(repository.values.single.name, 'Morning plan');
      expect(repository.values.single.exercises.single.targetWeightKg, 25.5);
      expect(find.text('Morning plan'), findsOneWidget);
    },
  );

  testWidgets(
    'edits template settings, removes exercise, and preserves failed edits',
    (tester) async {
      final library = const LocalExerciseRepository();
      final repository = _TemplateRepository()
        ..values = [_seed(library.getAllBuiltInExercises().first)];
      await _pump(tester, repository);
      await _openTemplates(tester);
      await _scrollTemplatesAndTap(
        tester,
        find.byKey(Key('edit_workout_template_$templateKey')),
      );
      expect(find.textContaining('One or more saved exercises'), findsNothing);
      await _scrollEditorToEnd(tester);
      final removeExercise = find.byKey(const Key('template_remove_0'));
      expect(tester.widget<IconButton>(removeExercise).onPressed, isNotNull);
      await tester.ensureVisible(removeExercise);
      await tester.pumpAndSettle();
      await tester.tap(removeExercise);
      await tester.pumpAndSettle();
      await _scrollEditorToStart(tester);
      await tester.enterText(
        find.widgetWithText(TextField, 'Template name'),
        'Edited plan',
      );
      await _dismissKeyboard(tester);
      repository.failSave = WorkoutFailureKind.unavailable;
      await _scrollEditorToEnd(tester);
      await tester.tap(find.byKey(const Key('save_workout_template')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Your edits are still here'), findsOneWidget);
      expect(find.text('Edited plan'), findsOneWidget);
      repository.failSave = null;
      await _scrollEditorToEnd(tester);
      await tester.tap(find.byKey(const Key('save_workout_template')));
      await tester.pumpAndSettle();
      expect(repository.values.single.name, 'Edited plan');
      expect(repository.values.single.exercises, isEmpty);
    },
  );

  testWidgets('duplicates template content with new owner-scoped identity', (
    tester,
  ) async {
    final catalog = const LocalExerciseRepository().getAllBuiltInExercises();
    final original = WorkoutTemplate(
      id: templateKey,
      ownerId: ownerId,
      name: 'Strength plan',
      description: 'Three day rotation',
      createdAt: created,
      updatedAt: created,
      exercises: [
        WorkoutTemplateExercise(
          id: exerciseKey,
          templateId: templateKey,
          exercise: WorkoutExerciseReference(
            exerciseId: catalog[0].id,
            isCustom: false,
          ),
          order: 1,
          plannedSets: 4,
          targetRepetitions: 6,
          targetWeightKg: 42.5,
          notes: 'Controlled tempo',
        ),
        WorkoutTemplateExercise(
          id: '123e4567-e89b-42d3-a456-426614174012',
          templateId: templateKey,
          exercise: WorkoutExerciseReference(
            exerciseId: catalog[1].id,
            isCustom: false,
          ),
          order: 2,
          plannedSets: 2,
          targetRepetitions: 12,
        ),
      ],
    );
    final repository = _TemplateRepository()..values = [original];
    await _pump(tester, repository);
    await _openTemplates(tester);
    expect(find.textContaining('2 exercises · 6 planned sets'), findsOneWidget);
    expect(find.textContaining('1. ${catalog[0].name}'), findsOneWidget);
    expect(find.textContaining('2. ${catalog[1].name}'), findsOneWidget);

    expect(find.byTooltip('Duplicate Strength plan'), findsOneWidget);
    await _scrollTemplatesAndTap(
      tester,
      find.byKey(Key('duplicate_workout_template_$templateKey')),
    );
    expect(find.text('Duplicate template'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.widgetWithText(TextField, 'Template name'))
          .controller
          ?.text,
      'Copy of Strength plan',
    );
    expect(find.text('Controlled tempo'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextField, 'Template name'),
      'Strength plan v2',
    );
    await _dismissKeyboard(tester);
    await tester.pumpAndSettle();
    expect(find.text('Duplicate template'), findsOneWidget);
    repository.failSave = WorkoutFailureKind.unavailable;
    await tester.drag(find.byType(ListView).last, const Offset(0, -1200));
    await tester.pumpAndSettle();
    await _scrollEditorUntilBuilt(
      tester,
      find.byKey(const Key('save_workout_template')),
    );
    await tester.tap(find.byKey(const Key('save_workout_template')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Your edits are still here'), findsOneWidget);
    expect(repository.values, hasLength(1));
    await tester.drag(find.byType(ListView).last, const Offset(0, 1200));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(find.widgetWithText(TextField, 'Template name'))
          .controller
          ?.text,
      'Strength plan v2',
    );

    repository.failSave = null;
    await tester.drag(find.byType(ListView).last, const Offset(0, -1200));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('save_workout_template')));
    await tester.pumpAndSettle();
    expect(repository.values, hasLength(2));
    final copy = repository.values.last;
    expect(copy.id, isNot(original.id));
    expect(copy.ownerId, ownerId);
    expect(copy.name, 'Strength plan v2');
    expect(copy.description, original.description);
    expect(copy.exercises, hasLength(2));
    for (var index = 0; index < copy.exercises.length; index++) {
      final oldEntry = original.exercises[index];
      final newEntry = copy.exercises[index];
      expect(newEntry.id, isNot(oldEntry.id));
      expect(newEntry.templateId, copy.id);
      expect(newEntry.exercise.exerciseId, oldEntry.exercise.exerciseId);
      expect(newEntry.exercise.isCustom, oldEntry.exercise.isCustom);
      expect(newEntry.exercise.ownerUserId, oldEntry.exercise.ownerUserId);
      expect(newEntry.order, oldEntry.order);
      expect(newEntry.plannedSets, oldEntry.plannedSets);
      expect(newEntry.targetRepetitions, oldEntry.targetRepetitions);
      expect(newEntry.targetWeightKg, oldEntry.targetWeightKg);
      expect(newEntry.notes, oldEntry.notes);
    }
  });

  testWidgets('allows creating an explicitly empty template', (tester) async {
    final repository = _TemplateRepository();
    await _pump(tester, repository);
    await _openTemplates(tester);
    await tester.tap(find.byKey(const Key('create_workout_template')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Template name'),
      'Plan for later',
    );
    await _dismissKeyboard(tester);
    await _scrollEditorToEnd(tester);
    expect(find.text('No planned exercises yet'), findsOneWidget);
    expect(
      find.text('Choose exercises from your library to build this template.'),
      findsOneWidget,
    );
    await _scrollEditorToEnd(tester);
    await tester.tap(find.byKey(const Key('save_workout_template')));
    await tester.pumpAndSettle();
    expect(repository.values.single.name, 'Plan for later');
    expect(repository.values.single.exercises, isEmpty);
    expect(find.text('No exercises in this template yet.'), findsOneWidget);
  });

  testWidgets('up and down actions persist exercise order', (tester) async {
    final catalog = const LocalExerciseRepository().getAllBuiltInExercises();
    final first = catalog[0];
    final second = catalog[1];
    final repository = _TemplateRepository()
      ..values = [
        WorkoutTemplate(
          id: templateKey,
          ownerId: ownerId,
          name: 'Order test',
          createdAt: created,
          updatedAt: created,
          exercises: [
            for (var i = 0; i < 2; i++)
              WorkoutTemplateExercise(
                id: '123e4567-e89b-42d3-a456-42661417401${i + 2}',
                templateId: templateKey,
                exercise: WorkoutExerciseReference(
                  exerciseId: catalog[i].id,
                  isCustom: false,
                ),
                order: i + 1,
                plannedSets: 3,
              ),
          ],
        ),
      ];
    await _pump(tester, repository);
    await _openTemplates(tester);
    await _scrollTemplatesAndTap(
      tester,
      find.byKey(Key('edit_workout_template_$templateKey')),
    );
    final moveDown = find.byKey(const Key('template_move_down_0'));
    await _scrollEditorToEnd(tester);
    expect(tester.widget<IconButton>(moveDown).onPressed, isNotNull);
    await tester.ensureVisible(moveDown);
    await tester.pumpAndSettle();
    await tester.tap(moveDown);
    await tester.pumpAndSettle();
    await _scrollEditorToEnd(tester);
    await tester.tap(find.byKey(const Key('save_workout_template')));
    await tester.pumpAndSettle();
    expect(
      repository.values.single.exercises[0].exercise.exerciseId,
      second.id,
    );
    expect(repository.values.single.exercises[1].exercise.exerciseId, first.id);
  });

  testWidgets('template view renders under light and dark themes', (
    tester,
  ) async {
    final repository = _TemplateRepository();
    await _pump(tester, repository);
    await _openTemplates(tester);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(
      _reducedMotionApp(
        MaterialApp(
          theme: AppTheme.dark,
          home: Scaffold(
            body: WorkoutRepositoryScope(
              repositories: WorkoutRepositories(templates: repository),
              child: const ExerciseRepositoryScope(
                repository: LocalExerciseRepository(),
                child: WorkoutTemplatesPage(onLibraryPressed: _noop),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('No workout templates yet.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('template delete requires confirmation and refreshes the list', (
    tester,
  ) async {
    final library = const LocalExerciseRepository();
    final repository = _TemplateRepository()
      ..values = [_seed(library.getAllBuiltInExercises().first)];
    await _pump(tester, repository);
    await _openTemplates(tester);
    expect(find.byTooltip('Delete Upper body'), findsOneWidget);
    await _scrollTemplatesAndTap(
      tester,
      find.byKey(Key('delete_workout_template_$templateKey')),
    );
    expect(find.text('Delete template?'), findsOneWidget);
    expect(
      find.textContaining('Completed workout records are not changed.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancel').last);
    await tester.pumpAndSettle();
    expect(repository.values, hasLength(1));
    expect(find.byKey(Key('workout_template_$templateKey')), findsOneWidget);

    await _scrollTemplatesAndTap(
      tester,
      find.byKey(Key('delete_workout_template_$templateKey')),
    );
    await tester.tap(find.text('Delete template'));
    await tester.pumpAndSettle();
    expect(repository.values, isEmpty);
    expect(find.text('No workout templates yet.'), findsOneWidget);
  });

  testWidgets(
    'unavailable saved exercise reference cannot be silently removed',
    (tester) async {
      final repository = _TemplateRepository()
        ..values = [
          WorkoutTemplate(
            id: templateKey,
            ownerId: ownerId,
            name: 'Deleted exercise plan',
            createdAt: created,
            updatedAt: created,
            exercises: [
              WorkoutTemplateExercise(
                id: exerciseKey,
                templateId: templateKey,
                exercise: WorkoutExerciseReference(
                  exerciseId: '123e4567-e89b-42d3-a456-426614174099',
                  isCustom: true,
                  ownerUserId: ownerId,
                ),
                order: 1,
                plannedSets: 2,
              ),
            ],
          ),
        ];
      await _pump(
        tester,
        repository,
        exercises: LocalExerciseRepository(
          customGateway: _FakeTemplateCustomGateway(),
        ),
      );
      await _openTemplates(tester);
      await _scrollTemplatesAndTap(
        tester,
        find.byKey(Key('edit_workout_template_$templateKey')),
      );
      expect(find.textContaining('no longer available'), findsOneWidget);
      await _scrollEditorToEnd(tester);
      final save = tester.widget<FilledButton>(
        find.byKey(const Key('save_workout_template')),
      );
      expect(save.onPressed, isNull);
      expect(repository.values.single.exercises, hasLength(1));
    },
  );

  testWidgets('duplicate preserves unavailable custom refs and cannot save', (
    tester,
  ) async {
    final repository = _TemplateRepository()
      ..values = [
        WorkoutTemplate(
          id: templateKey,
          ownerId: ownerId,
          name: 'Custom plan',
          createdAt: created,
          updatedAt: created,
          exercises: [
            WorkoutTemplateExercise(
              id: exerciseKey,
              templateId: templateKey,
              exercise: WorkoutExerciseReference(
                exerciseId: '123e4567-e89b-42d3-a456-426614174099',
                isCustom: true,
                ownerUserId: ownerId,
              ),
              order: 1,
              plannedSets: 3,
            ),
          ],
        ),
      ];
    await _pump(
      tester,
      repository,
      exercises: LocalExerciseRepository(
        customGateway: _FakeTemplateCustomGateway(),
      ),
    );
    await _openTemplates(tester);
    expect(find.textContaining('Unavailable custom exercise'), findsOneWidget);
    await _scrollTemplatesAndTap(
      tester,
      find.byKey(Key('duplicate_workout_template_$templateKey')),
    );
    expect(find.textContaining('no longer available'), findsOneWidget);
    await _scrollEditorToEnd(tester);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('save_workout_template')))
          .onPressed,
      isNull,
    );
    expect(repository.values, hasLength(1));
    expect(repository.values.single.exercises, hasLength(1));
  });

  testWidgets(
    'Log from Template records every actual set together and preserves retry values',
    (tester) async {
      final catalog = const LocalExerciseRepository().getAllBuiltInExercises();
      final bench = catalog.firstWhere(
        (item) => item.id == 'barbell_bench_press',
      );
      final curl = catalog.firstWhere((item) => item.id == 'barbell_curl');
      final template = WorkoutTemplate(
        id: templateKey,
        ownerId: ownerId,
        name: 'Chest and Biceps',
        createdAt: created,
        updatedAt: created,
        exercises: [
          WorkoutTemplateExercise(
            id: exerciseKey,
            templateId: templateKey,
            exercise: WorkoutExerciseReference(
              exerciseId: bench.id,
              isCustom: false,
            ),
            order: 1,
            plannedSets: 3,
            targetRepetitions: 8,
            targetWeightKg: 40,
          ),
          WorkoutTemplateExercise(
            id: '123e4567-e89b-42d3-a456-426614174012',
            templateId: templateKey,
            exercise: WorkoutExerciseReference(
              exerciseId: curl.id,
              isCustom: false,
            ),
            order: 2,
            plannedSets: 2,
            targetRepetitions: 10,
            targetWeightKg: 15,
          ),
        ],
      );
      final templates = _TemplateRepository()..values = [template];
      final sessions = _ManualSessionRepository()..failBatch = true;
      await _pump(tester, templates, sessions: sessions);
      await _openTemplates(tester);

      final logButton = find.byKey(Key('log_workout_template_$templateKey'));
      await tester.ensureVisible(logButton);
      await tester.tap(logButton);
      await tester.pumpAndSettle();
      expect(find.text('Log from Template'), findsOneWidget);
      expect(find.text('Chest and Biceps'), findsOneWidget);
      expect(find.text('Planned exercise sequence'), findsOneWidget);
      expect(
        find.textContaining('manually recorded completed workout'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('template_log_exercise_0')), findsOneWidget);
      expect(find.textContaining(bench.name), findsOneWidget);
      expect(find.textContaining(curl.name), findsOneWidget);
      expect(find.textContaining('8 target reps'), findsOneWidget);
      expect(find.textContaining('10 target reps'), findsOneWidget);
      expect(find.byKey(const Key('template_set_reps_0_0')), findsNothing);
      expect(find.byKey(const Key('template_set_reps_1_0')), findsNothing);

      final addFirst = find.byKey(const Key('template_add_actual_set_0'));
      await tester.ensureVisible(addFirst);
      await tester.pumpAndSettle();
      await tester.tap(addFirst);
      await tester.pumpAndSettle();
      final addFirstAgain = find.byKey(const Key('template_add_actual_set_0'));
      await tester.ensureVisible(addFirstAgain);
      await tester.pumpAndSettle();
      await tester.tap(addFirstAgain);
      final addSecond = find.byKey(const Key('template_add_actual_set_1'));
      await tester.ensureVisible(addSecond);
      await tester.pumpAndSettle();
      await tester.tap(addSecond);
      await tester.pumpAndSettle();
      final firstReps = find.byKey(const Key('template_set_reps_0_0'));
      await tester.ensureVisible(firstReps);
      await tester.pumpAndSettle();
      await tester.enterText(firstReps, '6');
      final firstWeight = find.byKey(const Key('template_set_weight_0_0'));
      await tester.ensureVisible(firstWeight);
      await tester.pumpAndSettle();
      await tester.enterText(firstWeight, '32.5');
      final firstSecondReps = find.byKey(const Key('template_set_reps_0_1'));
      await tester.ensureVisible(firstSecondReps);
      await tester.pumpAndSettle();
      await tester.enterText(firstSecondReps, '5');
      final firstSecondWeight = find.byKey(
        const Key('template_set_weight_0_1'),
      );
      await tester.ensureVisible(firstSecondWeight);
      await tester.pumpAndSettle();
      await tester.enterText(firstSecondWeight, '25');
      final secondReps = find.byKey(const Key('template_set_reps_1_0'));
      await tester.ensureVisible(secondReps);
      await tester.pumpAndSettle();
      await tester.enterText(secondReps, '12');
      final secondWeight = find.byKey(const Key('template_set_weight_1_0'));
      await tester.ensureVisible(secondWeight);
      await tester.pumpAndSettle();
      await tester.enterText(secondWeight, '11');
      final duration = find.byKey(
        const Key('template_actual_duration_minutes'),
      );
      await tester.ensureVisible(duration);
      await tester.pumpAndSettle();
      await tester.enterText(duration, '24');

      final save = find.byKey(const Key('save_template_workout'));
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(sessions.saved, isEmpty);
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const Key('template_set_reps_0_0')),
            )
            .controller!
            .text,
        '6',
      );
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const Key('template_set_weight_1_0')),
            )
            .controller!
            .text,
        '11',
      );
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const Key('template_set_reps_0_1')),
            )
            .controller!
            .text,
        '5',
      );
      expect(tester.widget<TextFormField>(duration).controller!.text, '24');

      sessions.failBatch = false;
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(sessions.saved, hasLength(1));
      expect(sessions.saved.single.sourceTemplateId, templateKey);
      expect(sessions.lastBatch!.exercises, hasLength(2));
      expect(sessions.lastBatch!.exercises[0].sets, hasLength(2));
      expect(sessions.lastBatch!.exercises[0].sets[0].repetitions, 6);
      expect(sessions.lastBatch!.exercises[0].sets[0].weightKg, 32.5);
      expect(sessions.lastBatch!.exercises[0].sets[1].repetitions, 5);
      expect(sessions.lastBatch!.exercises[0].sets[1].weightKg, 25);
      expect(sessions.lastBatch!.exercises[1].sets.single.repetitions, 12);
      expect(sessions.lastBatch!.exercises[1].sets.single.weightKg, 11);
      expect(sessions.lastBatch!.recordedDurationSeconds, 24 * 60);
    },
  );

  testWidgets(
    'cardio template resolves cardio explicitly instead of reporting unavailable exercise',
    (tester) async {
      final catalog = const LocalExerciseRepository().getAllBuiltInExercises();
      final bench = catalog.firstWhere(
        (item) => item.id == 'barbell_bench_press',
      );
      final bike = catalog.firstWhere((item) => item.id == 'stationary_bike');
      final template = WorkoutTemplate(
        id: templateKey,
        ownerId: ownerId,
        name: 'Strength and Bike',
        createdAt: created,
        updatedAt: created,
        exercises: [
          WorkoutTemplateExercise(
            id: exerciseKey,
            templateId: templateKey,
            exercise: WorkoutExerciseReference(
              exerciseId: bench.id,
              isCustom: false,
            ),
            order: 1,
            plannedSets: 3,
          ),
          WorkoutTemplateExercise(
            id: '123e4567-e89b-42d3-a456-426614174012',
            templateId: templateKey,
            exercise: WorkoutExerciseReference(
              exerciseId: bike.id,
              isCustom: false,
            ),
            order: 2,
            plannedSets: 1,
          ),
        ],
      );
      final templates = _TemplateRepository()..values = [template];
      final sessions = _ManualSessionRepository();
      await _pump(
        tester,
        templates,
        sessions: sessions,
        exercises: LocalExerciseRepository(
          customGateway: _FakeTemplateCustomGateway(),
        ),
      );
      await _openTemplates(tester);

      expect(
        find.byKey(Key('template_cardio_note_$templateKey')),
        findsOneWidget,
      );
      expect(find.textContaining('Cardio'), findsWidgets);

      final logButton = find.byKey(Key('log_workout_template_$templateKey'));
      await _scrollTemplatesAndTap(tester, logButton);

      expect(
        find.textContaining('This template includes cardio.'),
        findsOneWidget,
      );
      expect(
        find.textContaining('exercise in this template is unavailable'),
        findsNothing,
      );
      expect(find.textContaining('Stationary Bike'), findsOneWidget);
      expect(
        find.byKey(const Key('template_cardio_exercise_note_1')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('template_add_actual_set_1')), findsNothing);
      expect(
        tester
            .widget<AppActionButton>(
              find.byKey(const Key('save_template_workout')),
            )
            .onPressed,
        isNull,
      );
    },
  );

  testWidgets(
    'template logging distinguishes custom exercise load failure from deleted reference and retries',
    (tester) async {
      final gateway = _FakeTemplateCustomGateway(
        failReads: true,
        rows: [
          {
            'id': '223e4567-e89b-42d3-a456-426614174088',
            'user_id': ownerId,
            'name': 'Kettlebell Floor Press',
            'category_id': 'chest',
            'description': 'Custom press variation.',
            'instructions': ['Press evenly.', 'Lower with control.'],
            'primary_muscles': ['Chest'],
            'secondary_muscles': const <String>[],
            'equipment': ['kettlebell'],
            'difficulty': 'beginner',
            'exercise_type': 'strength',
            'created_at': '2026-12-08T00:00:00.000Z',
            'updated_at': '2026-12-08T00:00:00.000Z',
          },
        ],
      );
      final template = WorkoutTemplate(
        id: templateKey,
        ownerId: ownerId,
        name: 'Custom Strength Plan',
        createdAt: created,
        updatedAt: created,
        exercises: [
          WorkoutTemplateExercise(
            id: exerciseKey,
            templateId: templateKey,
            exercise: WorkoutExerciseReference(
              exerciseId: '223e4567-e89b-42d3-a456-426614174088',
              isCustom: true,
              ownerUserId: ownerId,
            ),
            order: 1,
            plannedSets: 3,
          ),
        ],
      );
      final templates = _TemplateRepository()..values = [template];
      final sessions = _ManualSessionRepository();
      await _pump(
        tester,
        templates,
        sessions: sessions,
        exercises: LocalExerciseRepository(customGateway: gateway),
      );
      await _openTemplates(tester);

      expect(
        find.byKey(const Key('templates_custom_exercise_error')),
        findsOneWidget,
      );
      expect(
        find.textContaining('Custom exercise (could not load)'),
        findsOneWidget,
      );
      expect(find.textContaining('Unavailable custom exercise'), findsNothing);

      final logButton = find.byKey(Key('log_workout_template_$templateKey'));
      await _scrollTemplatesAndTap(tester, logButton);

      expect(
        find.byKey(const Key('template_custom_exercise_error')),
        findsOneWidget,
      );
      expect(
        find.textContaining('exercise in this template is unavailable'),
        findsNothing,
      );

      gateway.failReads = false;
      final retryButton = find.byKey(
        const Key('workout_log_custom_exercise_retry'),
      );
      await Scrollable.ensureVisible(
        tester.element(retryButton),
        alignment: 0.5,
      );
      await tester.pumpAndSettle();
      await tester.tap(retryButton);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('template_custom_exercise_error')),
        findsNothing,
      );
      expect(find.textContaining('Kettlebell Floor Press'), findsOneWidget);
      expect(
        tester
            .widget<AppActionButton>(
              find.byKey(const Key('save_template_workout')),
            )
            .onPressed,
        isNotNull,
      );
    },
  );

  testWidgets(
    'template card refines hierarchy, description truncation, compact metadata, sequence numbering, and destructive Delete styling',
    (tester) async {
      final catalog = const LocalExerciseRepository().getAllBuiltInExercises();
      const fullDescription =
          'Structured upper-body hypertrophy block designed for progressive overload across two weekly sessions with controlled eccentrics, full range of motion, two-minute rest periods on compound lifts, and careful shoulder warm-ups before working sets.';
      final template = WorkoutTemplate(
        id: templateKey,
        ownerId: ownerId,
        name: 'Upper Push Focus',
        description: fullDescription,
        createdAt: created,
        updatedAt: created,
        exercises: [
          WorkoutTemplateExercise(
            id: exerciseKey,
            templateId: templateKey,
            exercise: WorkoutExerciseReference(
              exerciseId: catalog[0].id,
              isCustom: false,
            ),
            order: 1,
            plannedSets: 3,
            targetRepetitions: 8,
            targetWeightKg: 40,
          ),
          WorkoutTemplateExercise(
            id: '123e4567-e89b-42d3-a456-426614174012',
            templateId: templateKey,
            exercise: WorkoutExerciseReference(
              exerciseId: catalog[1].id,
              isCustom: false,
            ),
            order: 2,
            plannedSets: 2,
            targetRepetitions: 12,
          ),
        ],
      );
      final repository = _TemplateRepository()..values = [template];
      await _pump(tester, repository);
      await _openTemplates(tester);

      final card = find.byKey(Key('workout_template_$templateKey'));
      expect(card, findsOneWidget);

      // Legacy header, avatar, chip, and popup menu patterns are removed.
      expect(
        find.descendant(of: card, matching: find.byType(SectionHeader)),
        findsNothing,
      );
      expect(
        find.descendant(of: card, matching: find.byType(CircleAvatar)),
        findsNothing,
      );
      expect(
        find.descendant(of: card, matching: find.byType(Chip)),
        findsNothing,
      );
      expect(
        find.descendant(
          of: card,
          matching: find.byWidgetPredicate(
            (widget) => widget is PopupMenuButton,
          ),
        ),
        findsNothing,
      );
      expect(find.text('Edit template'), findsNothing);
      expect(find.textContaining('plans only'), findsNothing);

      // Title and description hierarchy plus 3-line truncation preview.
      final pageTitle = tester.widget<Text>(find.text('Workout Templates'));
      final cardTitle = tester.widget<Text>(
        find.byKey(Key('workout_template_title_$templateKey')),
      );
      expect(
        cardTitle.style?.fontSize,
        AppTheme.light.textTheme.titleMedium?.fontSize,
      );
      expect(cardTitle.style?.fontWeight, FontWeight.w700);
      expect(cardTitle.style!.fontSize!, lessThan(pageTitle.style!.fontSize!));

      final cardDescription = tester.widget<Text>(
        find.byKey(Key('workout_template_description_$templateKey')),
      );
      expect(cardDescription.maxLines, 3);
      expect(cardDescription.overflow, TextOverflow.ellipsis);
      expect(
        cardDescription.style?.fontSize,
        AppTheme.light.textTheme.bodyMedium?.fontSize,
      );
      expect(
        cardDescription.style?.color,
        AppTheme.light.colorScheme.onSurfaceVariant,
      );

      // Compact borderless metadata with tabular figures and excluded separator semantics.
      final metadata = find.byKey(
        Key('workout_template_metadata_$templateKey'),
      );
      expect(metadata, findsOneWidget);
      final countsText = tester.widget<Text>(
        find.descendant(
          of: metadata,
          matching: find.text('2 exercises · 5 planned sets'),
        ),
      );
      expect(
        countsText.style?.fontSize,
        AppTheme.light.textTheme.bodySmall?.fontSize,
      );
      expect(
        countsText.style?.fontFeatures,
        contains(const FontFeature.tabularFigures()),
      );
      expect(countsText.semanticsLabel, '2 exercises, 5 planned sets');
      expect(
        find.descendant(
          of: metadata,
          matching: find.textContaining('Updated '),
        ),
        findsOneWidget,
      );
      final metadataSeparator = find.descendant(
        of: metadata,
        matching: find.text('·'),
      );
      expect(metadataSeparator, findsOneWidget);
      expect(
        find.descendant(
          of: metadata,
          matching: find.ancestor(
            of: metadataSeparator,
            matching: find.byType(ExcludeSemantics),
          ),
        ),
        findsOneWidget,
      );

      // Quieter sequence heading + TimelineRow without duplicated numbered CircleAvatar.
      final sequenceHeading = tester.widget<Text>(
        find.byKey(Key('workout_template_sequence_heading_$templateKey')),
      );
      expect(sequenceHeading.data, 'Planned exercise sequence');
      expect(
        sequenceHeading.style?.fontSize,
        AppTheme.light.textTheme.labelLarge?.fontSize,
      );
      final row0 = tester.widget<TimelineRow>(
        find.byKey(Key('template_plan_${templateKey}_0')),
      );
      final row1 = tester.widget<TimelineRow>(
        find.byKey(Key('template_plan_${templateKey}_1')),
      );
      expect(row0.leading, isNull);
      expect(row0.isLast, isFalse);
      expect(row0.title, '1. ${catalog[0].name}');
      expect(row1.leading, isNull);
      expect(row1.isLast, isTrue);
      expect(row1.title, '2. ${catalog[1].name}');

      // Unified footer action labels, icons, tooltips, and destructive Delete styling.
      final editFinder = find.byKey(Key('edit_workout_template_$templateKey'));
      final duplicateFinder = find.byKey(
        Key('duplicate_workout_template_$templateKey'),
      );
      final deleteFinder = find.byKey(
        Key('delete_workout_template_$templateKey'),
      );
      expect(editFinder, findsOneWidget);
      expect(duplicateFinder, findsOneWidget);
      expect(deleteFinder, findsOneWidget);
      expect(
        find.descendant(of: editFinder, matching: find.text('Edit')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: editFinder,
          matching: find.byIcon(Icons.edit_outlined),
        ),
        findsOneWidget,
      );
      expect(find.byTooltip('Edit Upper Push Focus'), findsOneWidget);
      expect(
        find.descendant(of: duplicateFinder, matching: find.text('Duplicate')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: duplicateFinder,
          matching: find.byIcon(Icons.copy_outlined),
        ),
        findsOneWidget,
      );
      expect(find.byTooltip('Duplicate Upper Push Focus'), findsOneWidget);
      expect(
        find.descendant(of: deleteFinder, matching: find.text('Delete')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: deleteFinder,
          matching: find.byIcon(Icons.delete_outline),
        ),
        findsOneWidget,
      );
      expect(find.byTooltip('Delete Upper Push Focus'), findsOneWidget);

      final editButton = tester.widget<ButtonStyleButton>(editFinder);
      final deleteButton = tester.widget<ButtonStyleButton>(deleteFinder);
      expect(
        editButton.style?.foregroundColor?.resolve(<WidgetState>{}),
        AppTheme.light.colorScheme.onSurfaceVariant,
      );
      expect(
        deleteButton.style?.foregroundColor?.resolve(<WidgetState>{}),
        AppTheme.light.colorScheme.error,
      );
      expect(tester.takeException(), isNull);

      // Opening Edit preserves the full untruncated description in the editor.
      await _scrollTemplatesAndTap(tester, editFinder);
      expect(
        tester
            .widget<TextField>(
              find.widgetWithText(TextField, 'Description (optional)'),
            )
            .controller
            ?.text,
        fullDescription,
      );
    },
  );

  testWidgets(
    'template card footer aligns cleanly on wide screens and wraps on narrow screens across 320 to 1280 px',
    (tester) async {
      final catalog = const LocalExerciseRepository().getAllBuiltInExercises();
      final template = WorkoutTemplate(
        id: templateKey,
        ownerId: ownerId,
        name: 'Full Body Progression',
        description: 'Balanced three-day strength template.',
        createdAt: created,
        updatedAt: created,
        exercises: [
          WorkoutTemplateExercise(
            id: exerciseKey,
            templateId: templateKey,
            exercise: WorkoutExerciseReference(
              exerciseId: catalog[0].id,
              isCustom: false,
            ),
            order: 1,
            plannedSets: 3,
            targetRepetitions: 8,
          ),
        ],
      );

      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 900);

      final repository = _TemplateRepository()..values = [template];
      await _pump(tester, repository);
      await _openTemplates(tester);

      for (final width in const [320.0, 360.0, 400.0, 600.0, 840.0, 1280.0]) {
        tester.view.physicalSize = Size(width, 900);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull, reason: 'width=$width');

        final cardRect = tester.getRect(
          find.byKey(Key('workout_template_$templateKey')),
        );
        final footerRect = tester.getRect(
          find.byKey(Key('workout_template_footer_$templateKey')),
        );
        final logRect = tester.getRect(
          find.byKey(Key('log_workout_template_$templateKey')),
        );
        final editRect = tester.getRect(
          find.byKey(Key('edit_workout_template_$templateKey')),
        );
        final duplicateRect = tester.getRect(
          find.byKey(Key('duplicate_workout_template_$templateKey')),
        );
        final deleteRect = tester.getRect(
          find.byKey(Key('delete_workout_template_$templateKey')),
        );

        for (final buttonRect in [
          logRect,
          editRect,
          duplicateRect,
          deleteRect,
        ]) {
          expect(
            buttonRect.height,
            greaterThanOrEqualTo(48),
            reason: 'touch target height at width=$width',
          );
          expect(
            buttonRect.width,
            greaterThanOrEqualTo(48),
            reason: 'touch target width at width=$width',
          );
          expect(
            buttonRect.left,
            greaterThanOrEqualTo(cardRect.left - 0.5),
            reason: 'left bound at width=$width',
          );
          expect(
            buttonRect.right,
            lessThanOrEqualTo(cardRect.right + 0.5),
            reason: 'right bound at width=$width',
          );
        }

        if (width <= 400) {
          expect(
            logRect.left,
            closeTo(footerRect.left, 0.5),
            reason: 'narrow primary start alignment at width=$width',
          );
          expect(
            editRect.top,
            greaterThanOrEqualTo(logRect.bottom - 0.5),
            reason: 'Edit below Log at width=$width',
          );
          expect(
            duplicateRect.top,
            greaterThanOrEqualTo(logRect.bottom - 0.5),
            reason: 'Duplicate below Log at width=$width',
          );
          expect(
            deleteRect.top,
            greaterThanOrEqualTo(logRect.bottom - 0.5),
            reason: 'Delete below Log at width=$width',
          );
          expect(
            editRect.left,
            closeTo(footerRect.left, 0.5),
            reason: 'narrow secondary row start aligned at width=$width',
          );
        } else if (width >= 840) {
          expect(
            logRect.left,
            closeTo(footerRect.left, 0.5),
            reason: 'wide primary left aligned at width=$width',
          );
          expect(
            deleteRect.right,
            closeTo(footerRect.right, 0.5),
            reason: 'wide management group right aligned at width=$width',
          );
          expect(
            logRect.right,
            lessThan(editRect.left),
            reason: 'wide separation between Log and Edit at width=$width',
          );
          expect(
            editRect.right,
            lessThanOrEqualTo(duplicateRect.left + 0.5),
            reason: 'Edit before Duplicate at width=$width',
          );
          expect(
            duplicateRect.right,
            lessThanOrEqualTo(deleteRect.left + 0.5),
            reason: 'Duplicate before Delete at width=$width',
          );
          expect(
            (logRect.center.dy - editRect.center.dy).abs(),
            lessThanOrEqualTo(1.0),
            reason: 'vertical center alignment Log vs Edit at width=$width',
          );
          expect(
            (logRect.center.dy - duplicateRect.center.dy).abs(),
            lessThanOrEqualTo(1.0),
            reason:
                'vertical center alignment Log vs Duplicate at width=$width',
          );
          expect(
            (logRect.center.dy - deleteRect.center.dy).abs(),
            lessThanOrEqualTo(1.0),
            reason: 'vertical center alignment Log vs Delete at width=$width',
          );
        } else {
          final isSingleRow =
              (logRect.center.dy - editRect.center.dy).abs() <= 1.0 &&
              logRect.right < editRect.left;
          final isStacked = editRect.top >= logRect.bottom - 0.5;
          expect(
            isSingleRow || isStacked,
            isTrue,
            reason: 'adaptive footer at width=$width',
          );
        }
      }
    },
  );

  testWidgets(
    'template card handles 320 px at 2.0x text scale, long names, empty template disabled log button, and dark theme',
    (tester) async {
      final catalog = const LocalExerciseRepository().getAllBuiltInExercises();
      const emptyTemplateId = '123e4567-e89b-42d3-a456-426614174020';
      const longName =
          'Progressive Upper and Lower Hypertrophy Conditioning Split with Controlled Tempo Focus';
      final populated = WorkoutTemplate(
        id: templateKey,
        ownerId: ownerId,
        name: longName,
        description: 'Two-part weekly template focused on balanced strength progression.',
        createdAt: created,
        updatedAt: created,
        exercises: [
          WorkoutTemplateExercise(
            id: exerciseKey,
            templateId: templateKey,
            exercise: WorkoutExerciseReference(
              exerciseId: catalog[0].id,
              isCustom: false,
            ),
            order: 1,
            plannedSets: 4,
            targetRepetitions: 6,
          ),
        ],
      );
      final emptyTemplate = WorkoutTemplate(
        id: emptyTemplateId,
        ownerId: ownerId,
        name: 'Draft Empty Routine',
        createdAt: created,
        updatedAt: created,
        exercises: const [],
      );

      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repository = _TemplateRepository()
        ..values = [populated, emptyTemplate];
      await _pump(tester, repository, textScale: 2);
      await _openTemplates(tester);

      expect(tester.takeException(), isNull);
      final longNameFinder = find.text(longName);
      await tester.scrollUntilVisible(
        longNameFinder,
        200,
        scrollable: _templatesScrollable(),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(longNameFinder, findsOneWidget);

      final populatedCard = find.byKey(Key('workout_template_$templateKey'));
      final cardRect = tester.getRect(populatedCard);
      final titleRect = tester.getRect(
        find.byKey(Key('workout_template_title_$templateKey')),
      );
      expect(titleRect.right, lessThanOrEqualTo(cardRect.right));

      final logFinder = find.byKey(Key('log_workout_template_$templateKey'));
      final editFinder = find.byKey(Key('edit_workout_template_$templateKey'));
      await tester.scrollUntilVisible(
        editFinder,
        200,
        scrollable: _templatesScrollable(),
      );
      await tester.pumpAndSettle();
      final logRect = tester.getRect(logFinder);
      final editRect = tester.getRect(editFinder);
      expect(editRect.top, greaterThanOrEqualTo(logRect.bottom - 0.5));
      expect(logRect.height, greaterThanOrEqualTo(48));
      expect(editRect.height, greaterThanOrEqualTo(48));
      expect(tester.takeException(), isNull);

      final emptyLogFinder = find.byKey(
        const Key('log_workout_template_$emptyTemplateId'),
      );
      await tester.scrollUntilVisible(
        emptyLogFinder,
        200,
        scrollable: _templatesScrollable(),
      );
      await tester.pumpAndSettle();
      expect(find.text('No exercises in this template yet.'), findsOneWidget);
      expect(find.text('0 exercises · 0 planned sets'), findsOneWidget);
      expect(
        tester.widget<ButtonStyleButton>(emptyLogFinder).onPressed,
        isNull,
      );
      expect(
        tester
            .widget<ButtonStyleButton>(
              find.byKey(const Key('edit_workout_template_$emptyTemplateId')),
            )
            .onPressed,
        isNotNull,
      );
      expect(
        tester
            .widget<ButtonStyleButton>(
              find.byKey(
                const Key('duplicate_workout_template_$emptyTemplateId'),
              ),
            )
            .onPressed,
        isNotNull,
      );
      expect(
        tester
            .widget<ButtonStyleButton>(
              find.byKey(const Key('delete_workout_template_$emptyTemplateId')),
            )
            .onPressed,
        isNotNull,
      );
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.dark,
            home: Scaffold(
              body: WorkoutRepositoryScope(
                repositories: WorkoutRepositories(templates: repository),
                child: ExerciseRepositoryScope(
                  repository: const LocalExerciseRepository(),
                  child: WorkoutTemplatesPage(
                    onLibraryPressed: _noop,
                    onLogTemplate: (_) {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final darkDelete = tester.widget<ButtonStyleButton>(
        find.byKey(Key('delete_workout_template_$templateKey')),
      );
      expect(
        darkDelete.style?.foregroundColor?.resolve(<WidgetState>{}),
        AppTheme.dark.colorScheme.error,
      );
    },
  );

  testWidgets(
    'editor adapts cleanly across 320 to 1280 px, centers within 720 px, places Planned configuration before Planned sets, and stacks Save before Cancel on narrow screens',
    (tester) async {
      final library = const LocalExerciseRepository();
      final bench = library.getAllBuiltInExercises().firstWhere(
        (item) => item.id == 'barbell_bench_press',
      );
      final repository = _TemplateRepository()..values = [_seed(bench)];

      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 900);

      await _pump(tester, repository);
      await _openTemplates(tester);
      await _scrollTemplatesAndTap(
        tester,
        find.byKey(Key('edit_workout_template_$templateKey')),
      );
      expect(find.byType(WorkoutTemplateEditorPage), findsOneWidget);

      for (final width in const [320.0, 360.0, 400.0, 840.0, 1280.0]) {
        tester.view.physicalSize = Size(width, 900);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'width=$width');

        final contentRect = tester.getRect(
          find.byKey(const Key('workout_template_editor_content')),
        );
        expect(
          contentRect.width,
          lessThanOrEqualTo(AppSizes.pageContentReading + 0.5),
          reason: '720 px max width at width=$width',
        );
        if (width >= 840) {
          expect(
            contentRect.width,
            closeTo(AppSizes.pageContentReading, 0.5),
            reason: 'reading width reached at width=$width',
          );
          expect(
            contentRect.center.dx,
            closeTo(width / 2, 1.0),
            reason: 'centered content at width=$width',
          );
        }

        final plannedHeading = find.byKey(
          const Key('template_planned_config_heading_0'),
        );
        final setsField = find.widgetWithText(TextField, 'Planned sets *');
        await _scrollEditorUntilBuilt(tester, plannedHeading);
        await _scrollEditorUntilBuilt(tester, setsField);
        expect(
          tester.getRect(plannedHeading).bottom,
          lessThanOrEqualTo(tester.getRect(setsField).top + 0.5),
          reason: 'Planned configuration above Planned sets at width=$width',
        );

        final saveFinder = find.byKey(const Key('save_workout_template'));
        final cancelFinder = find.byKey(const Key('cancel_workout_template'));
        await _scrollEditorUntilBuilt(tester, cancelFinder);
        await _scrollEditorUntilBuilt(tester, saveFinder);
        final saveRect = tester.getRect(saveFinder);
        final cancelRect = tester.getRect(cancelFinder);

        expect(saveRect.height, greaterThanOrEqualTo(48));
        expect(cancelRect.height, greaterThanOrEqualTo(48));

        if (width <= 400) {
          expect(
            saveRect.bottom,
            lessThanOrEqualTo(cancelRect.top - AppSpacing.sm + 0.5),
            reason: 'Save above Cancel with AppSpacing.sm gap at width=$width',
          );
        } else {
          expect(
            cancelRect.right,
            lessThanOrEqualTo(saveRect.left - AppSpacing.sm + 0.5),
            reason: 'Cancel left of Save on wide layout at width=$width',
          );
        }
      }
    },
  );

  testWidgets(
    'editor handles 1.5x and 2.0x text scaling without overflow and keeps touch targets accessible',
    (tester) async {
      final library = const LocalExerciseRepository();
      final bench = library.getAllBuiltInExercises().firstWhere(
        (item) => item.id == 'barbell_bench_press',
      );
      final repository = _TemplateRepository()..values = [_seed(bench)];

      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 800);

      for (final scale in const [1.5, 2.0]) {
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: AppTheme.light,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
              home: WorkoutTemplateEditorPage(
                repository: repository,
                exerciseRepository: library,
                template: _seed(bench),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'scale=$scale');

        final removeButton = find.byKey(const Key('template_remove_0'));
        await _scrollEditorUntilBuilt(tester, removeButton);
        final removeRect = tester.getRect(removeButton);
        expect(removeRect.width, greaterThanOrEqualTo(48));
        expect(removeRect.height, greaterThanOrEqualTo(48));

        final saveFinder = find.byKey(const Key('save_workout_template'));
        final cancelFinder = find.byKey(const Key('cancel_workout_template'));
        await _scrollEditorUntilBuilt(tester, cancelFinder);
        await _scrollEditorUntilBuilt(tester, saveFinder);
        expect(
          tester.getRect(saveFinder).bottom,
          lessThanOrEqualTo(tester.getRect(cancelFinder).top + 0.5),
          reason: 'stacked Save before Cancel at text scale $scale',
        );
        expect(tester.takeException(), isNull, reason: 'post-scroll $scale');
      }
    },
  );

  testWidgets(
    'editor validates name, sets, reps, and weight inline while synchronizing the live-region summary banner',
    (tester) async {
      final library = const LocalExerciseRepository();
      final chosen = library.getAllBuiltInExercises().first;
      final repository = _TemplateRepository();

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: WorkoutTemplateEditorPage(
              repository: repository,
              exerciseRepository: library,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Blank name triggers inline and summary validation.
      await _scrollEditorToEnd(tester);
      await tester.tap(find.byKey(const Key('save_workout_template')));
      await tester.pumpAndSettle();
      expect(
        find.text('Enter a template name between 1 and 100 characters.'),
        findsAtLeastNWidgets(2),
      );
      expect(find.byKey(const Key('template_form_error')), findsOneWidget);
      expect(
        find.ancestor(
          of: find.byKey(const Key('template_form_error')),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Semantics && widget.properties.liveRegion == true,
          ),
        ),
        findsOneWidget,
      );

      await _scrollEditorToStart(tester);
      await tester.enterText(
        find.widgetWithText(TextField, 'Template name'),
        'Validation Check',
      );
      await _dismissKeyboard(tester);

      final addButton = find.byKey(const Key('add_template_exercise'));
      await _scrollEditorUntilBuilt(tester, addButton);
      await tester.tap(addButton);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('pick_builtIn_${chosen.id}')));
      await tester.pumpAndSettle();

      // Newly added exercise keeps Planned sets initially empty.
      final setsField = find.widgetWithText(TextField, 'Planned sets *');
      await _scrollEditorUntilBuilt(tester, setsField);
      expect(tester.widget<TextField>(setsField).controller?.text, isEmpty);

      // Invalid numeric inputs are accepted into fields and caught inline + summary.
      await tester.enterText(setsField, 'abc');
      final repsField = find.widgetWithText(TextField, 'Target reps');
      await _scrollEditorUntilBuilt(tester, repsField);
      await tester.enterText(repsField, '0');
      final weightField = find.widgetWithText(
        TextField,
        'Target weight (kg, optional)',
      );
      await _scrollEditorUntilBuilt(tester, weightField);
      await tester.enterText(weightField, '-5');
      await _dismissKeyboard(tester);

      await _scrollEditorToEnd(tester);
      await tester.tap(find.byKey(const Key('save_workout_template')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('template_form_error')), findsOneWidget);
      expect(find.text('Use a whole number.'), findsOneWidget);
      expect(find.text('Use at least 1 rep.'), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const Key('template_form_error'))).data,
        'Weight must be 0 or more.',
      );
      expect(find.text('Weight must be 0 or more.'), findsNWidgets(2));
      expect(repository.values, isEmpty);
    },
  );

  testWidgets(
    'exercise picker adapts to narrow and wide viewports, supports search clearing, source and category filters, empty state, and Added indicators',
    (tester) async {
      final gateway = _FakeTemplateCustomGateway(
        rows: [
          {
            'id': '223e4567-e89b-42d3-a456-426614174088',
            'user_id': ownerId,
            'name': 'Kettlebell Floor Press',
            'category_id': 'chest',
            'description': 'Custom press variation.',
            'instructions': ['Press evenly.', 'Lower with control.'],
            'primary_muscles': ['Chest'],
            'secondary_muscles': const <String>[],
            'equipment': ['kettlebell'],
            'difficulty': 'beginner',
            'exercise_type': 'strength',
            'created_at': '2026-12-08T00:00:00.000Z',
            'updated_at': '2026-12-08T00:00:00.000Z',
          },
        ],
      );
      final library = LocalExerciseRepository(customGateway: gateway);
      final bench = library.getAllBuiltInExercises().firstWhere(
        (item) => item.id == 'barbell_bench_press',
      );
      final repository = _TemplateRepository();

      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 800);

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: WorkoutTemplateEditorPage(
              repository: repository,
              exerciseRepository: library,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Compact screen opens responsive bottom sheet.
      await _scrollEditorUntilBuilt(
        tester,
        find.byKey(const Key('add_template_exercise')),
      );
      await tester.tap(find.byKey(const Key('add_template_exercise')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('template_exercise_picker_sheet')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);

      // Search with no matches shows empty state and Clear search recovers.
      await tester.enterText(
        find.byKey(const Key('template_exercise_search')),
        'zzzz-nonexistent',
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('template_picker_empty_state')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('template_exercise_search_clear')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('template_picker_clear_filters')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('template_picker_empty_state')),
        findsNothing,
      );

      // Source filter isolates Custom exercises.
      await tester.tap(find.byKey(const Key('template_picker_source_custom')));
      await tester.pumpAndSettle();
      expect(find.text('Kettlebell Floor Press'), findsOneWidget);
      expect(find.byKey(Key('pick_builtIn_${bench.id}')), findsNothing);

      // Switch to Built-in + Chest category and select Bench Press.
      await tester.tap(
        find.byKey(const Key('template_picker_source_built_in')),
      );
      await tester.pumpAndSettle();
      final chestChip = find.byKey(const Key('template_picker_category_chest'));
      await Scrollable.ensureVisible(tester.element(chestChip), alignment: 0.5);
      await tester.pumpAndSettle();
      await tester.tap(chestChip);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('pick_builtIn_${bench.id}')));
      await tester.pumpAndSettle();

      // Reopen on wide viewport: opens constrained dialog <= 520 px and marks Added.
      tester.view.physicalSize = const Size(1024, 800);
      await tester.pumpAndSettle();
      await _scrollEditorUntilBuilt(
        tester,
        find.byKey(const Key('add_template_exercise')),
      );
      await tester.tap(find.byKey(const Key('add_template_exercise')));
      await tester.pumpAndSettle();
      final dialog = find.byKey(const Key('template_exercise_picker_dialog'));
      expect(dialog, findsOneWidget);
      final dialogSurface = find
          .descendant(of: dialog, matching: find.byType(Material))
          .first;
      final dialogSurfaceRect = tester.getRect(dialogSurface);
      expect(dialogSurfaceRect.width, greaterThanOrEqualTo(280));
      expect(dialogSurfaceRect.width, lessThanOrEqualTo(520.5));
      expect(dialogSurfaceRect.center.dx, closeTo(512, 0.5));
      await tester.enterText(
        find.byKey(const Key('template_exercise_search')),
        bench.name,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(Key('pick_added_builtIn_${bench.id}')), findsOneWidget);

      // Defensive duplicate-selection SnackBar still fires if tapped again.
      await tester.tap(find.byKey(Key('pick_builtIn_${bench.id}')));
      await tester.pumpAndSettle();
      expect(
        find.text('That exercise is already in this template.'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'retrying custom exercise load failure restores saved custom exercise and preserves entered edits',
    (tester) async {
      final gateway = _FakeTemplateCustomGateway(
        failReads: true,
        rows: [
          {
            'id': '223e4567-e89b-42d3-a456-426614174088',
            'user_id': ownerId,
            'name': 'Kettlebell Floor Press',
            'category_id': 'chest',
            'description': 'Custom press variation.',
            'instructions': ['Press evenly.', 'Lower with control.'],
            'primary_muscles': ['Chest'],
            'secondary_muscles': const <String>[],
            'equipment': ['kettlebell'],
            'difficulty': 'beginner',
            'exercise_type': 'strength',
            'created_at': '2026-12-08T00:00:00.000Z',
            'updated_at': '2026-12-08T00:00:00.000Z',
          },
        ],
      );
      final template = WorkoutTemplate(
        id: templateKey,
        ownerId: ownerId,
        name: 'Custom Strength Plan',
        createdAt: created,
        updatedAt: created,
        exercises: [
          WorkoutTemplateExercise(
            id: exerciseKey,
            templateId: templateKey,
            exercise: WorkoutExerciseReference(
              exerciseId: '223e4567-e89b-42d3-a456-426614174088',
              isCustom: true,
              ownerUserId: ownerId,
            ),
            order: 1,
            plannedSets: 3,
          ),
        ],
      );
      final repository = _TemplateRepository()..values = [template];

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: WorkoutTemplateEditorPage(
              repository: repository,
              exerciseRepository: LocalExerciseRepository(
                customGateway: gateway,
              ),
              template: template,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Distinguishes recoverable load failure from permanently unavailable reference.
      expect(find.textContaining('no longer available'), findsNothing);
      expect(
        find.byKey(const Key('template_editor_retry_exercises')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('template_unavailable_exercise_1')),
        findsOneWidget,
      );
      expect(find.text('Custom exercise (could not load)'), findsOneWidget);

      // Enter edits before retrying; Retry must preserve them.
      await tester.enterText(
        find.widgetWithText(TextField, 'Template name'),
        'Updated Custom Plan',
      );
      await _dismissKeyboard(tester);

      gateway.failReads = false;
      final retryButton = find.byKey(
        const Key('template_editor_retry_exercises'),
      );
      await _scrollEditorUntilBuilt(tester, retryButton);
      await tester.tap(retryButton);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('template_editor_exercise_status')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('template_unavailable_exercise_1')),
        findsNothing,
      );
      expect(find.text('Kettlebell Floor Press'), findsOneWidget);
      expect(
        tester
            .widget<TextField>(find.widgetWithText(TextField, 'Template name'))
            .controller
            ?.text,
        'Updated Custom Plan',
      );
      await _scrollEditorToEnd(tester);
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const Key('save_workout_template')),
            )
            .onPressed,
        isNotNull,
      );
    },
  );

  testWidgets(
    'unavailable saved references show read-only count, visible placeholders, and disable mutations',
    (tester) async {
      final template = WorkoutTemplate(
        id: templateKey,
        ownerId: ownerId,
        name: 'Missing Reference Plan',
        createdAt: created,
        updatedAt: created,
        exercises: [
          WorkoutTemplateExercise(
            id: exerciseKey,
            templateId: templateKey,
            exercise: WorkoutExerciseReference(
              exerciseId: '123e4567-e89b-42d3-a456-426614174099',
              isCustom: true,
              ownerUserId: ownerId,
            ),
            order: 1,
            plannedSets: 4,
          ),
        ],
      );
      final repository = _TemplateRepository()..values = [template];

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: WorkoutTemplateEditorPage(
              repository: repository,
              exerciseRepository: LocalExerciseRepository(
                customGateway: _FakeTemplateCustomGateway(),
              ),
              template: template,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('1 unavailable saved entry'), findsOneWidget);
      expect(find.textContaining('no longer available'), findsOneWidget);
      expect(
        find.byKey(const Key('template_unavailable_exercise_1')),
        findsOneWidget,
      );
      expect(find.text('Unavailable saved exercise'), findsOneWidget);
      expect(
        tester
            .widget<TextField>(find.widgetWithText(TextField, 'Template name'))
            .enabled,
        isFalse,
      );
      expect(
        tester
            .widget<ButtonStyleButton>(
              find.byKey(const Key('add_template_exercise')),
            )
            .onPressed,
        isNull,
      );
      await _scrollEditorToEnd(tester);
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const Key('save_workout_template')),
            )
            .onPressed,
        isNull,
      );
    },
  );

  testWidgets(
    'editor displays Cardio metadata, guidance, duplicate name clamping, dark theme, and destructive Remove styling',
    (tester) async {
      final library = const LocalExerciseRepository();
      final bike = library.getAllBuiltInExercises().firstWhere(
        (item) => item.id == 'stationary_bike',
      );
      final longName = 'A' * 98;
      final cardioTemplate = WorkoutTemplate(
        id: templateKey,
        ownerId: ownerId,
        name: longName,
        createdAt: created,
        updatedAt: created,
        exercises: [
          WorkoutTemplateExercise(
            id: exerciseKey,
            templateId: templateKey,
            exercise: WorkoutExerciseReference(
              exerciseId: bike.id,
              isCustom: false,
            ),
            order: 1,
            plannedSets: 2,
          ),
        ],
      );
      final repository = _TemplateRepository()..values = [cardioTemplate];

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.dark,
            home: WorkoutTemplateEditorPage(
              repository: repository,
              exerciseRepository: library,
              template: cardioTemplate,
              duplicate: true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Duplicate prefill is clamped to <= 100 chars.
      final prefilledName = tester
          .widget<TextField>(find.widgetWithText(TextField, 'Template name'))
          .controller!
          .text;
      expect(prefilledName.length, lessThanOrEqualTo(100));
      expect(prefilledName.startsWith('Copy of '), isTrue);

      // Cardio badge and guidance render cleanly in dark theme.
      final cardioBadge = find.byKey(
        const Key('template_editor_cardio_badge_0'),
      );
      await _scrollEditorUntilBuilt(tester, cardioBadge);
      expect(cardioBadge, findsOneWidget);
      expect(
        find.byKey(const Key('template_editor_cardio_note_0')),
        findsOneWidget,
      );
      expect(
        find.textContaining('logged through the Cardio workflow'),
        findsOneWidget,
      );

      // Remove icon uses dark theme destructive error color.
      final removeButton = tester.widget<IconButton>(
        find.byKey(const Key('template_remove_0')),
      );
      expect(removeButton.color, AppTheme.dark.colorScheme.error);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'template editor saves and restores per-hand lb targets, plate targets, and nullable targets',
    (tester) async {
      const library = LocalExerciseRepository();
      final dumbbell = library.getAllBuiltInExercises().firstWhere(
        (item) => item.id == 'incline_dumbbell_chest_press',
      );
      final cable = library.getAllBuiltInExercises().firstWhere(
        (item) => item.id == 'cable_chest_fly',
      );
      final seeded = WorkoutTemplate(
        id: templateKey,
        ownerId: ownerId,
        name: 'Target Metadata Plan',
        createdAt: created,
        updatedAt: created,
        exercises: [
          WorkoutTemplateExercise(
            id: exerciseKey,
            templateId: templateKey,
            exercise: WorkoutExerciseReference(
              exerciseId: dumbbell.id,
              isCustom: false,
            ),
            order: 1,
            plannedSets: 3,
            targetRepetitions: 10,
            targetLoadType: WorkoutLoadType.mass,
            targetLoadValue: 20,
            targetLoadUnit: WorkoutLoadUnit.lb,
            targetLoadBasis: WorkoutLoadBasis.perHand,
          ),
          WorkoutTemplateExercise(
            id: '123e4567-e89b-42d3-a456-426614174019',
            templateId: templateKey,
            exercise: WorkoutExerciseReference(
              exerciseId: cable.id,
              isCustom: false,
            ),
            order: 2,
            plannedSets: 3,
            targetRepetitions: 12,
            targetLoadType: WorkoutLoadType.plateCount,
            targetLoadValue: 5,
            targetLoadUnit: WorkoutLoadUnit.plate,
            targetLoadBasis: WorkoutLoadBasis.notApplicable,
          ),
        ],
      );
      final repository = _TemplateRepository()..values = [seeded];
      await _pump(tester, repository);
      await _openTemplates(tester);

      expect(
        find.textContaining('20 lb per hand (18.144 kg total) target'),
        findsOneWidget,
      );
      expect(find.textContaining('5 plates target'), findsOneWidget);

      await _scrollTemplatesAndTap(
        tester,
        find.byKey(Key('edit_workout_template_$templateKey')),
      );
      final canonicalPreview = find.byKey(
        const Key('template_target_load_0_canonical_preview'),
      );
      await _scrollEditorUntilBuilt(tester, canonicalPreview);
      expect(canonicalPreview, findsOneWidget);
      await _scrollEditorToEnd(tester);
      await tester.tap(find.byKey(const Key('save_workout_template')));
      await tester.pumpAndSettle();

      final savedDb = repository.values.single.exercises[0];
      expect(savedDb.targetLoadType, WorkoutLoadType.mass);
      expect(savedDb.targetLoadValue, 20);
      expect(savedDb.targetLoadUnit, WorkoutLoadUnit.lb);
      expect(savedDb.targetLoadBasis, WorkoutLoadBasis.perHand);
      expect(savedDb.targetWeightKg, 18.144);
      final savedCable = repository.values.single.exercises[1];
      expect(savedCable.targetLoadType, WorkoutLoadType.plateCount);
      expect(savedCable.targetLoadValue, 5);
      expect(savedCable.targetLoadUnit, WorkoutLoadUnit.plate);
      expect(savedCable.targetLoadBasis, WorkoutLoadBasis.notApplicable);
      expect(savedCable.targetWeightKg, isNull);
    },
  );
}

class _FakeTemplateCustomGateway implements CustomExerciseGateway {
  _FakeTemplateCustomGateway({this.rows = const [], this.failReads = false});

  final List<ExerciseDataRow> rows;
  bool failReads;

  @override
  String? get authenticatedUserId => ownerId;

  @override
  Future<List<ExerciseDataRow>> selectOwned(String userId) async {
    if (failReads) throw Exception('network unavailable');
    return rows;
  }

  @override
  Future<ExerciseDataRow> insertOwned(
    String userId,
    ExerciseDataRow row,
  ) async => row;

  @override
  Future<ExerciseDataRow?> updateOwned(
    String userId,
    String exerciseId,
    ExerciseDataRow row,
  ) async => null;

  @override
  Future<bool> deleteOwned(String userId, String exerciseId) async => false;
}

void _noop() {}
