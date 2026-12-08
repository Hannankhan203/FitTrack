import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/features/workouts/data/exercise_repository.dart';
import 'package:fittrack/features/workouts/domain/exercise.dart';
import 'package:fittrack/features/workouts/domain/workout_models.dart';
import 'package:fittrack/features/workouts/domain/workout_repositories.dart';
import 'package:fittrack/features/workouts/presentation/exercise_repository_scope.dart';
import 'package:fittrack/features/workouts/presentation/workout_repository_scope.dart';
import 'package:fittrack/features/workouts/presentation/workouts_page.dart';
import 'package:fittrack/features/workouts/presentation/workout_templates_page.dart';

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

Future<void> _pump(WidgetTester tester, _TemplateRepository repository) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
      ),
      darkTheme: ThemeData.dark(useMaterial3: true),
      home: Scaffold(
        body: WorkoutRepositoryScope(
          repositories: WorkoutRepositories(templates: repository),
          child: const ExerciseRepositoryScope(
            repository: LocalExerciseRepository(),
            child: WorkoutsPage(),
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

void main() {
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
      await tester.tap(find.byKey(const Key('templates_back_to_library')));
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
      expect(find.text('Create template'), findsOneWidget);
      await tester.drag(find.byType(ListView).last, const Offset(0, -600));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const Key('save_workout_template')),
      );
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
      await tester.tap(find.text('Upper body'));
      await tester.pumpAndSettle();
      expect(find.textContaining('One or more saved exercises'), findsNothing);
      await tester.tap(find.byTooltip('Remove exercise'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Template name'),
        'Edited plan',
      );
      repository.failSave = WorkoutFailureKind.unavailable;
      await tester.tap(find.byKey(const Key('save_workout_template')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Your edits are still here'), findsOneWidget);
      expect(find.text('Edited plan'), findsOneWidget);
      repository.failSave = null;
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

    await tester.tap(find.byTooltip('Template actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Duplicate'));
    await tester.pumpAndSettle();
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
    await tester.pumpAndSettle();
    expect(find.text('Duplicate template'), findsOneWidget);
    repository.failSave = WorkoutFailureKind.unavailable;
    await tester.drag(find.byType(ListView).last, const Offset(0, -1200));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('save_workout_template')));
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
    expect(
      find.text('Add exercises from your library to build this template.'),
      findsOneWidget,
    );
    await tester.ensureVisible(find.byKey(const Key('save_workout_template')));
    await tester.tap(find.byKey(const Key('save_workout_template')));
    await tester.pumpAndSettle();
    expect(repository.values.single.name, 'Plan for later');
    expect(repository.values.single.exercises, isEmpty);
    expect(find.text('Empty template'), findsOneWidget);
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
    await tester.tap(find.text('Order test'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Move down').first);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).last, const Offset(0, -900));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('save_workout_template')));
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
      MaterialApp(
        theme: ThemeData.dark(useMaterial3: true),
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
    await tester.tap(find.byTooltip('Template actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete').last);
    await tester.pumpAndSettle();
    expect(find.text('Delete template?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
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
      await _pump(tester, repository);
      await _openTemplates(tester);
      await tester.tap(find.text('Deleted exercise plan'));
      await tester.pumpAndSettle();
      expect(find.textContaining('no longer available'), findsOneWidget);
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
    await _pump(tester, repository);
    await _openTemplates(tester);
    expect(find.textContaining('Unavailable custom exercise'), findsOneWidget);
    await tester.tap(find.byTooltip('Template actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Duplicate'));
    await tester.pumpAndSettle();
    expect(find.textContaining('no longer available'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('save_workout_template')))
          .onPressed,
      isNull,
    );
    expect(repository.values, hasLength(1));
    expect(repository.values.single.exercises, hasLength(1));
  });
}

void _noop() {}
