import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/core/constants/app_spacing.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/workouts/data/exercise_repository.dart';
import 'package:fittrack/features/workouts/domain/exercise.dart';
import 'package:fittrack/features/workouts/domain/exercise_category.dart';
import 'package:fittrack/features/workouts/domain/exercise_repository.dart';
import 'package:fittrack/features/workouts/presentation/exercise_form_page.dart';
import 'package:fittrack/features/workouts/presentation/exercise_repository_scope.dart';

void main() {
  testWidgets('validates required exercise fields', (tester) async {
    await _open(tester);
    await _scrollToControl(
      tester,
      find.byKey(const Key('custom_exercise_save')),
    );
    await tester.tap(find.byKey(const Key('custom_exercise_save')));
    await tester.pumpAndSettle();
    expect(find.text('This field is required.'), findsWidgets);
  });

  testWidgets(
    'unavailable save explains remote requirement and keeps entries',
    (tester) async {
      await _open(tester);
      await tester.enterText(
        find.byKey(const Key('custom_exercise_name')),
        'My saved movement',
      );
      await tester.ensureVisible(
        find.byKey(const Key('custom_exercise_description')),
      );
      await tester.pump();
      await tester.enterText(
        find.byKey(const Key('custom_exercise_description')),
        'A description entered by the user.',
      );
      await tester.ensureVisible(
        find.byKey(const Key('custom_exercise_primary_muscles')),
      );
      await tester.pump();
      await tester.enterText(
        find.byKey(const Key('custom_exercise_primary_muscles')),
        'Chest',
      );
      await tester.ensureVisible(
        find.byKey(const Key('custom_exercise_instruction_1')),
      );
      await tester.pump();
      await tester.enterText(
        find.byKey(const Key('custom_exercise_instruction_1')),
        'Set up carefully.',
      );
      await tester.ensureVisible(
        find.byKey(const Key('custom_exercise_instruction_2')),
      );
      await tester.pump();
      await tester.enterText(
        find.byKey(const Key('custom_exercise_instruction_2')),
        'Move with control.',
      );
      await _scrollToControl(
        tester,
        find.byKey(const Key('custom_exercise_save')),
      );
      await tester.tap(find.byKey(const Key('custom_exercise_save')));
      await tester.pumpAndSettle();

      expect(find.textContaining('authenticated account'), findsOneWidget);
      expect(
        find.textContaining('Custom exercises are temporarily unavailable'),
        findsOneWidget,
      );
      expect(find.textContaining('Supabase'), findsNothing);
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const Key('custom_exercise_name')),
            )
            .controller!
            .text,
        'My saved movement',
      );
      expect(
        find.textContaining('Your changes are still here'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'renders all five structured sections and required/optional labels',
    (tester) async {
      await _open(tester);

      expect(find.text('Add exercise'), findsOneWidget);
      expect(
        find.byKey(const Key('exercise_form_section_basic')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('exercise_form_section_classification')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('exercise_form_section_muscles')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('exercise_form_section_equipment')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('exercise_form_section_instructions')),
        findsOneWidget,
      );

      expect(find.text('Basic details'), findsOneWidget);
      expect(find.text('Classification'), findsOneWidget);
      expect(find.text('Muscles targeted'), findsOneWidget);
      expect(find.text('Equipment'), findsOneWidget);
      expect(find.text('Instructions'), findsOneWidget);

      expect(find.text('Exercise name *'), findsOneWidget);
      expect(find.text('Description *'), findsOneWidget);
      expect(find.text('Category *'), findsOneWidget);
      expect(find.text('Difficulty *'), findsOneWidget);
      expect(find.text('Exercise type *'), findsOneWidget);
      expect(find.text('Primary muscles *'), findsOneWidget);
      expect(find.text('Secondary muscles (optional)'), findsOneWidget);
      expect(find.text('Create exercise'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
    },
  );

  testWidgets(
    'regression: submits valid default category without manually changing dropdown and pops true',
    (tester) async {
      final repo = _FakeFormExerciseRepository();
      bool? routeResult;

      await _openInRoute(
        tester,
        repository: repo,
        onResult: (value) => routeResult = value,
      );

      await _fillMinimumValidForm(tester);
      await _scrollToControl(
        tester,
        find.byKey(const Key('custom_exercise_save')),
      );
      await tester.tap(find.byKey(const Key('custom_exercise_save')));
      await tester.pumpAndSettle();

      expect(repo.createCalls, 1);
      expect(
        repo.lastCreatedDraft?.categoryId,
        const LocalExerciseRepository().categories.first.id,
      );
      expect(repo.lastCreatedDraft?.secondaryMuscles, isEmpty);
      expect(find.text('Exercise created.'), findsOneWidget);
      expect(routeResult, isTrue);
    },
  );

  testWidgets(
    'hydrates and edits existing custom exercise while preserving category and instructions',
    (tester) async {
      final existing = Exercise(
        id: '223e4567-e89b-42d3-a456-426614174010',
        name: 'Custom Landmine Press',
        categoryId: 'shoulders',
        description: 'Angled shoulder press using a barbell sleeve.',
        instructions: const [
          'Brace your core and hold the sleeve at shoulder height.',
          'Press smoothly upward and forward along the arc.',
          'Lower under control without leaning back.',
        ],
        primaryMuscles: const ['Front Deltoids'],
        secondaryMuscles: const ['Upper Chest', 'Triceps'],
        equipment: const [Equipment.barbell, Equipment.weightPlate],
        difficulty: ExerciseDifficulty.intermediate,
        type: ExerciseType.strength,
        source: ExerciseSource.custom,
        ownerUserId: _ownerId,
      );
      final repo = _FakeFormExerciseRepository();
      bool? routeResult;

      await _openInRoute(
        tester,
        repository: repo,
        initialExercise: existing,
        onResult: (value) => routeResult = value,
      );

      expect(find.text('Edit exercise'), findsOneWidget);
      expect(find.text('Save changes'), findsOneWidget);
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const Key('custom_exercise_name')),
            )
            .controller!
            .text,
        'Custom Landmine Press',
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('custom_exercise_category')),
          matching: find.text('Shoulders'),
        ),
        findsOneWidget,
      );
      expect(find.text('Intermediate'), findsOneWidget);
      expect(find.text('Strength'), findsOneWidget);
      expect(find.text('Front Deltoids'), findsWidgets);
      expect(find.text('Upper Chest'), findsWidgets);
      expect(find.text('Triceps'), findsWidgets);
      expect(find.text('3 / 20 steps'), findsOneWidget);
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const Key('custom_exercise_instruction_3')),
            )
            .controller!
            .text,
        'Lower under control without leaning back.',
      );

      await tester.ensureVisible(
        find.byKey(const Key('custom_exercise_instruction_2')),
      );
      await tester.pump();
      await tester.enterText(
        find.byKey(const Key('custom_exercise_instruction_2')),
        '   Press smoothly upward and slightly forward.   ',
      );
      await _scrollToControl(
        tester,
        find.byKey(const Key('custom_exercise_save')),
      );
      await tester.tap(find.byKey(const Key('custom_exercise_save')));
      await tester.pumpAndSettle();

      expect(repo.updateCalls, 1);
      expect(repo.lastUpdatedExercise?.categoryId, 'shoulders');
      expect(repo.lastUpdatedExercise?.instructions, [
        'Brace your core and hold the sleeve at shoulder height.',
        'Press smoothly upward and slightly forward.',
        'Lower under control without leaning back.',
      ]);
      expect(find.text('Exercise updated.'), findsOneWidget);
      expect(routeResult, isTrue);
    },
  );

  testWidgets('blocks editing custom exercise not owned by active user', (
    tester,
  ) async {
    final otherUsersExercise = Exercise(
      id: '223e4567-e89b-42d3-a456-426614174011',
      name: 'Other User Movement',
      categoryId: 'chest',
      description: 'Owned by someone else.',
      instructions: const ['Step one.', 'Step two.'],
      primaryMuscles: const ['Chest'],
      difficulty: ExerciseDifficulty.beginner,
      type: ExerciseType.strength,
      source: ExerciseSource.custom,
      ownerUserId: '999e4567-e89b-42d3-a456-426614174099',
    );
    await _open(
      tester,
      repository: _FakeFormExerciseRepository(),
      initialExercise: otherUsersExercise,
    );
    expect(find.text('Exercise unavailable'), findsOneWidget);
    expect(
      find.text('Only your own custom exercises can be edited.'),
      findsOneWidget,
    );
  });

  testWidgets(
    'supports muscle suggestion chips, custom entries, removal, and case-insensitive duplicate prevention',
    (tester) async {
      await _open(tester);

      final primaryInput = find.byKey(
        const Key('custom_exercise_primary_muscles'),
      );
      final addPrimaryButton = find.byKey(const Key('add_primary_muscle'));
      await tester.ensureVisible(primaryInput);
      await tester.pump();
      await tester.enterText(primaryInput, 'Serratus Anterior');
      await tester.ensureVisible(addPrimaryButton);
      await tester.pumpAndSettle();
      await tester.tap(addPrimaryButton);
      await tester.pumpAndSettle();

      expect(
        find.widgetWithText(InputChip, 'Serratus Anterior'),
        findsOneWidget,
      );
      expect(find.text('Required · 1 of 10 selected'), findsOneWidget);

      // Case-insensitive duplicate is blocked cleanly.
      await tester.enterText(primaryInput, 'serratus anterior');
      await tester.tap(find.byKey(const Key('add_primary_muscle')));
      await tester.pumpAndSettle();
      expect(
        find.text('“serratus anterior” is already added.'),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(InputChip, 'Serratus Anterior'),
        findsOneWidget,
      );

      // Selecting a suggestion chip adds it and removes it from suggestions.
      final chestSuggestion = find
          .descendant(
            of: find.byKey(const Key('exercise_form_section_muscles')),
            matching: find.widgetWithText(ActionChip, 'Chest'),
          )
          .first;
      await tester.ensureVisible(chestSuggestion);
      await tester.pumpAndSettle();
      await tester.tap(chestSuggestion);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(InputChip, 'Chest'), findsOneWidget);
      expect(find.text('Required · 2 of 10 selected'), findsOneWidget);

      // Removing a chip decreases the selected count.
      final chip = tester.widget<InputChip>(
        find.widgetWithText(InputChip, 'Serratus Anterior'),
      );
      chip.onDeleted!();
      await tester.pumpAndSettle();
      expect(find.widgetWithText(InputChip, 'Serratus Anterior'), findsNothing);
      expect(find.text('Required · 1 of 10 selected'), findsOneWidget);
    },
  );

  testWidgets(
    'enforces Equipment.none mutual exclusivity with other equipment',
    (tester) async {
      final repo = _FakeFormExerciseRepository();
      await _open(tester, repository: repo);

      final noneChip = find.byKey(const Key('equipment_chip_none'));
      final barbellChip = find.byKey(const Key('equipment_chip_barbell'));
      final benchChip = find.byKey(const Key('equipment_chip_bench'));

      expect(find.text('No equipment'), findsOneWidget);
      expect(tester.widget<FilterChip>(noneChip).selected, isTrue);

      await tester.ensureVisible(barbellChip);
      await tester.pumpAndSettle();
      await tester.tap(barbellChip);
      await tester.pumpAndSettle();
      expect(tester.widget<FilterChip>(barbellChip).selected, isTrue);
      expect(tester.widget<FilterChip>(noneChip).selected, isFalse);

      await tester.ensureVisible(benchChip);
      await tester.pumpAndSettle();
      await tester.tap(benchChip);
      await tester.pumpAndSettle();
      expect(tester.widget<FilterChip>(benchChip).selected, isTrue);

      await tester.ensureVisible(noneChip);
      await tester.pumpAndSettle();
      await tester.tap(noneChip);
      await tester.pumpAndSettle();
      expect(tester.widget<FilterChip>(noneChip).selected, isTrue);
      expect(tester.widget<FilterChip>(barbellChip).selected, isFalse);
      expect(tester.widget<FilterChip>(benchChip).selected, isFalse);
    },
  );

  testWidgets(
    'instruction builder starts with 2 steps, adds/removes steps, enforces 2-20 bounds, and blocks blank steps',
    (tester) async {
      final repo = _FakeFormExerciseRepository();
      await _open(tester, repository: repo);

      expect(
        find.byKey(const Key('custom_exercise_instruction_1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('custom_exercise_instruction_2')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('custom_exercise_instruction_3')),
        findsNothing,
      );
      expect(find.text('2 / 20 steps'), findsOneWidget);

      // Remove buttons disabled at minimum of 2 steps.
      expect(
        tester
            .widget<IconButton>(
              find.byKey(const Key('remove_instruction_step_1')),
            )
            .onPressed,
        isNull,
      );

      // Add up to 20 steps and verify Add step disables at 20.
      final addStepButton = find.byKey(const Key('add_instruction_step'));
      for (var step = 3; step <= 20; step++) {
        await tester.ensureVisible(addStepButton);
        await tester.pump();
        await tester.tap(addStepButton);
        await tester.pump();
      }
      await tester.pumpAndSettle();

      expect(find.text('20 / 20 steps'), findsOneWidget);
      expect(
        find.byKey(const Key('custom_exercise_instruction_20')),
        findsOneWidget,
      );
      expect(tester.widget<OutlinedButton>(addStepButton).onPressed, isNull);
      expect(find.text('Maximum of 20 steps reached.'), findsOneWidget);

      // Removing a step drops back down and re-enables Add step.
      final remove20 = find.byKey(const Key('remove_instruction_step_20'));
      await tester.ensureVisible(remove20);
      await tester.pumpAndSettle();
      await tester.tap(remove20);
      await tester.pumpAndSettle();
      expect(find.text('19 / 20 steps'), findsOneWidget);
      expect(tester.widget<OutlinedButton>(addStepButton).onPressed, isNotNull);

      // Fill basic required fields + step 1 only; blank remaining steps block save.
      await _fillBasicAndPrimaryMuscle(tester);
      await tester.ensureVisible(
        find.byKey(const Key('custom_exercise_instruction_1')),
      );
      await tester.pump();
      await tester.enterText(
        find.byKey(const Key('custom_exercise_instruction_1')),
        'Step one only.',
      );
      await _scrollToControl(
        tester,
        find.byKey(const Key('custom_exercise_save')),
      );
      await tester.tap(find.byKey(const Key('custom_exercise_save')));
      await tester.pumpAndSettle();

      expect(repo.createCalls, 0);
      expect(
        find.byKey(const Key('custom_exercise_instructions_error')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'prevents duplicate submissions while saving and preserves values on persistence errors',
    (tester) async {
      final completer = Completer<ExerciseRepositoryResult<Exercise>>();
      final delayedRepo = _FakeFormExerciseRepository(pendingCreate: completer);

      await _open(tester, repository: delayedRepo);
      await _fillMinimumValidForm(tester);

      final saveFinder = find.byKey(const Key('custom_exercise_save'));
      await _scrollToControl(tester, saveFinder);
      await tester.tap(saveFinder);
      await tester.pump();

      expect(find.text('Saving…'), findsOneWidget);
      expect(tester.widget<FilledButton>(saveFinder).onPressed, isNull);
      expect(
        tester
            .widget<OutlinedButton>(
              find.byKey(const Key('custom_exercise_cancel')),
            )
            .onPressed,
        isNull,
      );
      await tester.tap(saveFinder, warnIfMissed: false);
      await tester.pump();
      expect(delayedRepo.createCalls, 1);

      completer.complete(
        const ExerciseRepositoryFailure(
          ExerciseRepositoryFailureKind.duplicateName,
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('You already have a custom exercise with this name.'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const Key('custom_exercise_name')),
            )
            .controller!
            .text,
        'Custom Press Variation',
      );
    },
  );

  testWidgets('cancel returns false without calling repository', (
    tester,
  ) async {
    final repo = _FakeFormExerciseRepository();
    bool? routeResult;

    await _openInRoute(
      tester,
      repository: repo,
      onResult: (value) => routeResult = value,
    );
    await _scrollToControl(
      tester,
      find.byKey(const Key('custom_exercise_cancel')),
    );
    await tester.tap(find.byKey(const Key('custom_exercise_cancel')));
    await tester.pumpAndSettle();

    expect(repo.createCalls, 0);
    expect(routeResult, isFalse);
  });

  testWidgets(
    'supports narrow viewports, wide reading constraints, dark mode, enlarged text, and accessibility semantics',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;

      const cases = <({double width, ThemeMode theme, double textScale})>[
        (width: 320, theme: ThemeMode.light, textScale: 1.0),
        (width: 320, theme: ThemeMode.dark, textScale: 2.0),
        (width: 390, theme: ThemeMode.light, textScale: 1.5),
        (width: 720, theme: ThemeMode.dark, textScale: 1.5),
        (width: 1024, theme: ThemeMode.light, textScale: 2.0),
      ];

      for (final testCase in cases) {
        tester.view.physicalSize = Size(testCase.width, 900);
        await _open(
          tester,
          themeMode: testCase.theme,
          textScale: testCase.textScale,
        );

        expect(tester.takeException(), isNull);
        final cardRect = tester.getRect(
          find.byKey(const Key('exercise_form_section_basic')),
        );
        expect(
          cardRect.width,
          lessThanOrEqualTo(AppSizes.pageContentReading + 0.01),
        );
      }

      // Verify accessibility semantics for section headings, live error, and targets.
      tester.view.physicalSize = const Size(390, 900);
      final semantics = tester.ensureSemantics();
      try {
        await _open(tester);
        for (final heading in [
          'Basic details',
          'Classification',
          'Muscles targeted',
          'Equipment',
          'Instructions',
          'Primary muscles *',
          'Secondary muscles (optional)',
        ]) {
          expect(
            tester
                .getSemantics(find.text(heading))
                .getSemanticsData()
                .flagsCollection
                .isHeader,
            isTrue,
          );
        }

        final saveButton = find.byKey(const Key('custom_exercise_save'));
        final cancelButton = find.byKey(const Key('custom_exercise_cancel'));
        await _scrollToControl(tester, saveButton);
        expect(
          tester.getSize(saveButton).height,
          greaterThanOrEqualTo(AppSizes.minimumTapTarget),
        );
        expect(
          tester.getSize(cancelButton).height,
          greaterThanOrEqualTo(AppSizes.minimumTapTarget),
        );

        await tester.tap(saveButton);
        await tester.pumpAndSettle();

        final stepError = find.byKey(
          const Key('custom_exercise_instructions_error'),
        );
        expect(stepError, findsOneWidget);
        expect(
          tester
              .getSemantics(stepError)
              .getSemanticsData()
              .flagsCollection
              .isLiveRegion,
          isTrue,
        );
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'regression: new Add Exercise builds primary and secondary muscle suggestions up to limit without error',
    (tester) async {
      await _open(tester);

      expect(tester.takeException(), isNull);

      final primary = _suggestionLabels(
        tester,
        const Key('primary_muscle_suggestions'),
      );
      final secondary = _suggestionLabels(
        tester,
        const Key('secondary_muscle_suggestions'),
      );

      expect(primary, hasLength(8));
      expect(secondary, hasLength(8));
      expect(primary, [
        'Chest',
        'Triceps',
        'Front Deltoids',
        'Upper Chest',
        'Core',
        'Lats',
        'Biceps',
        'Upper Back',
      ]);
      expect(secondary, primary);
    },
  );

  testWidgets(
    'regression: edit mode builds suggestions and excludes preselected primary and secondary muscles',
    (tester) async {
      final existing = Exercise(
        id: '223e4567-e89b-42d3-a456-426614174020',
        name: 'Custom Shoulder Press',
        categoryId: 'shoulders',
        description: 'Overhead pressing pattern for shoulder strength.',
        instructions: const [
          'Hold weights just above shoulder height.',
          'Press smoothly overhead without arching.',
        ],
        primaryMuscles: const ['front deltoids'],
        secondaryMuscles: const ['UPPER CHEST', 'triceps'],
        equipment: const [Equipment.dumbbell],
        difficulty: ExerciseDifficulty.intermediate,
        type: ExerciseType.strength,
        source: ExerciseSource.custom,
        ownerUserId: _ownerId,
      );

      await _open(
        tester,
        repository: _FakeFormExerciseRepository(),
        initialExercise: existing,
      );

      expect(tester.takeException(), isNull);

      final primary = _suggestionLabels(
        tester,
        const Key('primary_muscle_suggestions'),
      );
      final secondary = _suggestionLabels(
        tester,
        const Key('secondary_muscle_suggestions'),
      );

      expect(primary, hasLength(8));
      expect(secondary, hasLength(8));

      expect(
        primary.map((m) => m.toLowerCase()),
        isNot(contains('front deltoids')),
      );
      expect(
        secondary.map((m) => m.toLowerCase()),
        isNot(
          anyOf(
            contains('front deltoids'),
            contains('upper chest'),
            contains('triceps'),
          ),
        ),
      );
    },
  );

  testWidgets(
    'regression: muscle suggestions exclude selected primary and secondary muscles case-insensitively',
    (tester) async {
      await _open(tester);

      final primaryInput = find.byKey(
        const Key('custom_exercise_primary_muscles'),
      );
      final addPrimaryButton = find.byKey(const Key('add_primary_muscle'));
      await tester.ensureVisible(primaryInput);
      await tester.pump();
      await tester.enterText(primaryInput, '  chest  ');
      await tester.ensureVisible(addPrimaryButton);
      await tester.pumpAndSettle();
      await tester.tap(addPrimaryButton);
      await tester.pumpAndSettle();

      var primary = _suggestionLabels(
        tester,
        const Key('primary_muscle_suggestions'),
      );
      var secondary = _suggestionLabels(
        tester,
        const Key('secondary_muscle_suggestions'),
      );

      expect(primary, hasLength(8));
      expect(secondary, hasLength(8));
      expect(primary.map((m) => m.toLowerCase()), isNot(contains('chest')));
      expect(secondary.map((m) => m.toLowerCase()), isNot(contains('chest')));
      expect(primary, contains('Triceps'));
      expect(secondary, contains('Triceps'));

      final secondaryInput = find.byKey(
        const Key('custom_exercise_secondary_muscles'),
      );
      final addSecondaryButton = find.byKey(const Key('add_secondary_muscle'));
      await tester.ensureVisible(secondaryInput);
      await tester.pump();
      await tester.enterText(secondaryInput, 'TRICEPS');
      await tester.ensureVisible(addSecondaryButton);
      await tester.pumpAndSettle();
      await tester.tap(addSecondaryButton);
      await tester.pumpAndSettle();

      primary = _suggestionLabels(
        tester,
        const Key('primary_muscle_suggestions'),
      );
      secondary = _suggestionLabels(
        tester,
        const Key('secondary_muscle_suggestions'),
      );

      expect(primary, hasLength(8));
      expect(secondary, hasLength(8));
      expect(primary, contains('Triceps'));
      expect(secondary.map((m) => m.toLowerCase()), isNot(contains('triceps')));
      expect(secondary.map((m) => m.toLowerCase()), isNot(contains('chest')));
    },
  );

  testWidgets(
    'regression: muscle suggestions deduplicate across capitalization, preserve category-first ordering, and cap at limit',
    (tester) async {
      final repo = _FakeFormExerciseRepository(
        builtInExercises: [
          Exercise(
            id: 'test_chest_one',
            name: 'Test Chest Press',
            categoryId: 'chest',
            description: 'First chest movement for suggestion ordering.',
            instructions: const ['Set position.', 'Press steadily.'],
            primaryMuscles: const ['Chest'],
            secondaryMuscles: const ['Triceps', 'Upper Chest'],
            difficulty: ExerciseDifficulty.beginner,
            type: ExerciseType.strength,
            source: ExerciseSource.builtIn,
          ),
          Exercise(
            id: 'test_chest_two',
            name: 'Test Chest Fly',
            categoryId: 'chest',
            description: 'Second chest movement with case duplicates.',
            instructions: const ['Open arms.', 'Bring hands together.'],
            primaryMuscles: const ['CHEST', 'upper chest'],
            secondaryMuscles: const ['triceps', 'Serratus'],
            difficulty: ExerciseDifficulty.beginner,
            type: ExerciseType.strength,
            source: ExerciseSource.builtIn,
          ),
          Exercise(
            id: 'test_back_one',
            name: 'Test Back Row',
            categoryId: 'back',
            description: 'Back movement supplying overflow suggestions.',
            instructions: const ['Hinge hips.', 'Pull toward torso.'],
            primaryMuscles: const ['Lats', 'Rhomboids'],
            secondaryMuscles: const ['Biceps', 'Rear Delts', 'Traps'],
            difficulty: ExerciseDifficulty.intermediate,
            type: ExerciseType.strength,
            source: ExerciseSource.builtIn,
          ),
          Exercise(
            id: 'test_back_two',
            name: 'Test Back Extension',
            categoryId: 'back',
            description: 'Extra back movement beyond suggestion limit.',
            instructions: const ['Brace trunk.', 'Extend spine smoothly.'],
            primaryMuscles: const ['Lower Back'],
            secondaryMuscles: const ['Glutes'],
            difficulty: ExerciseDifficulty.beginner,
            type: ExerciseType.strength,
            source: ExerciseSource.builtIn,
          ),
        ],
      );

      await _open(tester, repository: repo);

      final primary = _suggestionLabels(
        tester,
        const Key('primary_muscle_suggestions'),
      );

      expect(primary, [
        'Chest',
        'Triceps',
        'Upper Chest',
        'Serratus',
        'Lats',
        'Rhomboids',
        'Biceps',
        'Rear Delts',
      ]);
      expect(primary, hasLength(8));
      expect(primary, isNot(contains('Traps')));
      expect(primary, isNot(contains('Lower Back')));
    },
  );

  testWidgets(
    'selecting Cardio category automatically switches exercise type to Cardio and submits Cardio type',
    (tester) async {
      final repo = _FakeFormExerciseRepository();
      bool? routeResult;

      await _openInRoute(
        tester,
        repository: repo,
        onResult: (value) => routeResult = value,
      );

      await _fillMinimumValidForm(tester);

      await _selectDropdownOption(
        tester,
        const Key('custom_exercise_category'),
        'Cardio',
      );

      expect(
        tester
            .widget<DropdownButtonFormField<ExerciseType>>(
              find.byKey(const Key('custom_exercise_type')),
            )
            .initialValue,
        ExerciseType.cardio,
      );

      await _scrollToControl(
        tester,
        find.byKey(const Key('custom_exercise_save')),
      );
      await tester.tap(find.byKey(const Key('custom_exercise_save')));
      await tester.pumpAndSettle();

      expect(repo.createCalls, 1);
      expect(repo.lastCreatedDraft?.categoryId, 'cardio');
      expect(repo.lastCreatedDraft?.type, ExerciseType.cardio);
      expect(routeResult, isTrue);
    },
  );

  testWidgets(
    'initialCategoryId cardio pre-selects Cardio category and type while respecting manual override',
    (tester) async {
      await _open(tester, initialCategoryId: 'cardio');

      expect(
        tester
            .widget<DropdownButtonFormField<String>>(
              find.byKey(const Key('custom_exercise_category')),
            )
            .initialValue,
        'cardio',
      );
      expect(
        tester
            .widget<DropdownButtonFormField<ExerciseType>>(
              find.byKey(const Key('custom_exercise_type')),
            )
            .initialValue,
        ExerciseType.cardio,
      );

      // Switching away without manually setting type reverts default to Strength.
      await _selectDropdownOption(
        tester,
        const Key('custom_exercise_category'),
        'Back',
      );

      expect(
        tester
            .widget<DropdownButtonFormField<ExerciseType>>(
              find.byKey(const Key('custom_exercise_type')),
            )
            .initialValue,
        ExerciseType.strength,
      );

      // Selecting Cardio re-syncs to Cardio, and manually overriding type is
      // preserved when switching away from Cardio.
      await _selectDropdownOption(
        tester,
        const Key('custom_exercise_category'),
        'Cardio',
      );
      expect(
        tester
            .widget<DropdownButtonFormField<ExerciseType>>(
              find.byKey(const Key('custom_exercise_type')),
            )
            .initialValue,
        ExerciseType.cardio,
      );

      await _selectDropdownOption(
        tester,
        const Key('custom_exercise_type'),
        'Bodyweight',
      );
      expect(
        tester
            .widget<DropdownButtonFormField<ExerciseType>>(
              find.byKey(const Key('custom_exercise_type')),
            )
            .initialValue,
        ExerciseType.bodyweight,
      );

      await _selectDropdownOption(
        tester,
        const Key('custom_exercise_category'),
        'Chest',
      );
      expect(
        tester
            .widget<DropdownButtonFormField<ExerciseType>>(
              find.byKey(const Key('custom_exercise_type')),
            )
            .initialValue,
        ExerciseType.bodyweight,
      );
    },
  );

  testWidgets(
    'cardio category renders Instructions labels and allows saving without muscles, equipment, or instructions',
    (tester) async {
      final repo = _FakeFormExerciseRepository();
      bool? routeResult;

      await _openInRoute(
        tester,
        repository: repo,
        onResult: (value) => routeResult = value,
      );

      await _selectDropdownOption(
        tester,
        const Key('custom_exercise_category'),
        'Cardio',
      );

      // Cardio labels replace Steps labels and mark primary muscles optional.
      expect(find.text('Primary muscles (optional)'), findsOneWidget);
      expect(find.text('Primary muscles *'), findsNothing);
      expect(find.text('Optional · none selected'), findsNWidgets(2));
      expect(
        find.text(
          'Optional. Select any equipment used, or leave none selected.',
        ),
        findsOneWidget,
      );
      expect(find.text('Optional. Add up to 20 instructions.'), findsOneWidget);
      expect(find.text('2 / 20 instructions'), findsOneWidget);
      expect(find.text('Instruction 1'), findsOneWidget);
      expect(find.text('Instruction 2'), findsOneWidget);
      expect(find.text('Add instruction'), findsOneWidget);
      expect(find.text('Step 1 *'), findsNothing);
      expect(find.text('Add step'), findsNothing);
      expect(find.text('2 / 20 steps'), findsNothing);

      // Clear default No equipment chip to verify empty equipment saves cleanly.
      final noneChip = find.byKey(const Key('equipment_chip_none'));
      await _scrollToControl(tester, noneChip);
      await tester.tap(noneChip);
      await tester.pumpAndSettle();
      expect(
        find.text(
          'No equipment selected — this exercise will save without required equipment.',
        ),
        findsOneWidget,
      );

      // Remove optional instruction fields down to zero and verify Add instruction still works.
      final removeStep2 = find.byKey(const Key('remove_instruction_step_2'));
      await _scrollToControl(tester, removeStep2);
      await tester.tap(removeStep2);
      await tester.pumpAndSettle();
      final removeStep1 = find.byKey(const Key('remove_instruction_step_1'));
      await _scrollToControl(tester, removeStep1);
      await tester.tap(removeStep1);
      await tester.pumpAndSettle();
      expect(find.text('0 / 20 instructions'), findsOneWidget);
      expect(
        find.text('No instructions added yet. Add optional guidance below.'),
        findsOneWidget,
      );

      await _scrollToControl(
        tester,
        find.byKey(const Key('custom_exercise_name')),
      );
      await tester.enterText(
        find.byKey(const Key('custom_exercise_name')),
        'Tempo Trail Jog',
      );
      await _scrollToControl(
        tester,
        find.byKey(const Key('custom_exercise_description')),
      );
      await tester.enterText(
        find.byKey(const Key('custom_exercise_description')),
        'Steady aerobic run over rolling terrain.',
      );

      await _scrollToControl(
        tester,
        find.byKey(const Key('custom_exercise_save')),
      );
      await tester.tap(find.byKey(const Key('custom_exercise_save')));
      await tester.pumpAndSettle();

      expect(repo.createCalls, 1);
      expect(repo.lastCreatedDraft?.categoryId, 'cardio');
      expect(repo.lastCreatedDraft?.type, ExerciseType.cardio);
      expect(repo.lastCreatedDraft?.primaryMuscles, isEmpty);
      expect(repo.lastCreatedDraft?.secondaryMuscles, isEmpty);
      expect(repo.lastCreatedDraft?.equipment, isEmpty);
      expect(repo.lastCreatedDraft?.instructions, isEmpty);
      expect(routeResult, isTrue);
    },
  );

  testWidgets(
    'cardio category keeps optional fields editable and saves 1 instruction cleanly',
    (tester) async {
      final repo = _FakeFormExerciseRepository();
      await _open(tester, repository: repo, initialCategoryId: 'cardio');

      await _scrollToControl(
        tester,
        find.byKey(const Key('custom_exercise_name')),
      );
      await tester.enterText(
        find.byKey(const Key('custom_exercise_name')),
        'Air Bike Cruise',
      );
      await _scrollToControl(
        tester,
        find.byKey(const Key('custom_exercise_description')),
      );
      await tester.enterText(
        find.byKey(const Key('custom_exercise_description')),
        'Moderate-intensity steady ride.',
      );
      await _scrollToControl(
        tester,
        find.byKey(const Key('custom_exercise_primary_muscles')),
      );
      await tester.enterText(
        find.byKey(const Key('custom_exercise_primary_muscles')),
        'Quadriceps',
      );
      await _scrollToControl(
        tester,
        find.byKey(const Key('custom_exercise_secondary_muscles')),
      );
      await tester.enterText(
        find.byKey(const Key('custom_exercise_secondary_muscles')),
        'Calves',
      );
      final bikeChip = find.byKey(const Key('equipment_chip_stationaryBike'));
      await _scrollToControl(tester, bikeChip);
      await tester.tap(bikeChip);
      await tester.pumpAndSettle();

      // Enter only Instruction 1 and leave Instruction 2 blank.
      await _scrollToControl(
        tester,
        find.byKey(const Key('custom_exercise_instruction_1')),
      );
      await tester.enterText(
        find.byKey(const Key('custom_exercise_instruction_1')),
        'Keep cadence between 60 and 70 RPM.',
      );

      await _scrollToControl(
        tester,
        find.byKey(const Key('custom_exercise_save')),
      );
      await tester.tap(find.byKey(const Key('custom_exercise_save')));
      await tester.pumpAndSettle();

      expect(repo.createCalls, 1);
      expect(repo.lastCreatedDraft?.primaryMuscles, ['Quadriceps']);
      expect(repo.lastCreatedDraft?.secondaryMuscles, ['Calves']);
      expect(repo.lastCreatedDraft?.equipment, [Equipment.stationaryBike]);
      expect(repo.lastCreatedDraft?.instructions, [
        'Keep cadence between 60 and 70 RPM.',
      ]);
    },
  );

  testWidgets(
    'switching between Strength and Cardio updates labels and validation without losing entered values',
    (tester) async {
      final repo = _FakeFormExerciseRepository();
      await _open(tester, repository: repo);

      await _scrollToControl(
        tester,
        find.byKey(const Key('custom_exercise_name')),
      );
      await tester.enterText(
        find.byKey(const Key('custom_exercise_name')),
        'Sled Conditioning',
      );
      await _scrollToControl(
        tester,
        find.byKey(const Key('custom_exercise_description')),
      );
      await tester.enterText(
        find.byKey(const Key('custom_exercise_description')),
        'Short turf push efforts.',
      );

      // Add muscle, select dumbbell, enter one step, and trigger Strength validation.
      await _scrollToControl(
        tester,
        find.byKey(const Key('custom_exercise_primary_muscles')),
      );
      await tester.enterText(
        find.byKey(const Key('custom_exercise_primary_muscles')),
        'Quadriceps',
      );
      await _scrollToControl(
        tester,
        find.byKey(const Key('add_primary_muscle')),
      );
      await tester.tap(find.byKey(const Key('add_primary_muscle')));
      await tester.pumpAndSettle();

      final dumbbellChip = find.byKey(const Key('equipment_chip_dumbbell'));
      await _scrollToControl(tester, dumbbellChip);
      await tester.tap(dumbbellChip);
      await tester.pumpAndSettle();

      await _scrollToControl(
        tester,
        find.byKey(const Key('custom_exercise_instruction_1')),
      );
      await tester.enterText(
        find.byKey(const Key('custom_exercise_instruction_1')),
        'Drive through the balls of your feet.',
      );

      await _scrollToControl(
        tester,
        find.byKey(const Key('custom_exercise_save')),
      );
      await tester.tap(find.byKey(const Key('custom_exercise_save')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('custom_exercise_instructions_error')),
        findsOneWidget,
      );

      // Switch to Cardio: clears instruction requirement error and preserves entered data.
      await _selectDropdownOption(
        tester,
        const Key('custom_exercise_category'),
        'Cardio',
      );

      expect(
        find.byKey(const Key('custom_exercise_instructions_error')),
        findsNothing,
      );
      expect(find.text('Primary muscles (optional)'), findsOneWidget);
      expect(find.text('2 / 20 instructions'), findsOneWidget);
      expect(find.widgetWithText(InputChip, 'Quadriceps'), findsOneWidget);
      expect(tester.widget<FilterChip>(dumbbellChip).selected, isTrue);
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const Key('custom_exercise_instruction_1')),
            )
            .controller!
            .text,
        'Drive through the balls of your feet.',
      );

      // Remove empty Instruction 2 while in Cardio, then switch back to Chest.
      final removeStep2 = find.byKey(const Key('remove_instruction_step_2'));
      await _scrollToControl(tester, removeStep2);
      await tester.tap(removeStep2);
      await tester.pumpAndSettle();
      expect(find.text('1 / 20 instructions'), findsOneWidget);

      await _selectDropdownOption(
        tester,
        const Key('custom_exercise_category'),
        'Chest',
      );

      expect(find.text('Primary muscles *'), findsOneWidget);
      expect(find.text('2 / 20 steps'), findsOneWidget);
      expect(find.text('Step 1 *'), findsOneWidget);
      expect(find.widgetWithText(InputChip, 'Quadriceps'), findsOneWidget);
      expect(tester.widget<FilterChip>(dumbbellChip).selected, isTrue);
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const Key('custom_exercise_instruction_1')),
            )
            .controller!
            .text,
        'Drive through the balls of your feet.',
      );

      // Strength validation still blocks saving with a blank Step 2.
      await _scrollToControl(
        tester,
        find.byKey(const Key('custom_exercise_save')),
      );
      await tester.tap(find.byKey(const Key('custom_exercise_save')));
      await tester.pumpAndSettle();
      expect(repo.createCalls, 0);
      expect(
        find.byKey(const Key('custom_exercise_instructions_error')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'edits previously saved cardio exercise with empty optional fields and preserves updates',
    (tester) async {
      final savedCardio = Exercise(
        id: '223e4567-e89b-42d3-a456-426614174030',
        name: 'Easy Outdoor Walk',
        categoryId: 'cardio',
        description: 'Relaxed recovery walk.',
        instructions: const [],
        primaryMuscles: const [],
        secondaryMuscles: const [],
        equipment: const [],
        difficulty: ExerciseDifficulty.beginner,
        type: ExerciseType.cardio,
        source: ExerciseSource.custom,
        ownerUserId: _ownerId,
      );
      final repo = _FakeFormExerciseRepository();
      bool? routeResult;

      await _openInRoute(
        tester,
        repository: repo,
        initialExercise: savedCardio,
        onResult: (value) => routeResult = value,
      );

      expect(find.text('Primary muscles (optional)'), findsOneWidget);
      expect(find.text('Optional · none selected'), findsNWidgets(2));
      expect(find.text('0 / 20 instructions'), findsOneWidget);
      expect(
        find.text(
          'No equipment selected — this exercise will save without required equipment.',
        ),
        findsOneWidget,
      );

      await _scrollToControl(
        tester,
        find.byKey(const Key('add_instruction_step')),
      );
      await tester.tap(find.byKey(const Key('add_instruction_step')));
      await tester.pumpAndSettle();
      expect(find.text('1 / 20 instructions'), findsOneWidget);
      await _scrollToControl(
        tester,
        find.byKey(const Key('custom_exercise_instruction_1')),
      );
      await tester.enterText(
        find.byKey(const Key('custom_exercise_instruction_1')),
        'Walk smoothly for 25 minutes.',
      );

      await _scrollToControl(
        tester,
        find.byKey(const Key('custom_exercise_save')),
      );
      await tester.tap(find.byKey(const Key('custom_exercise_save')));
      await tester.pumpAndSettle();

      expect(repo.updateCalls, 1);
      expect(repo.lastUpdatedExercise?.primaryMuscles, isEmpty);
      expect(repo.lastUpdatedExercise?.secondaryMuscles, isEmpty);
      expect(repo.lastUpdatedExercise?.equipment, isEmpty);
      expect(repo.lastUpdatedExercise?.instructions, [
        'Walk smoothly for 25 minutes.',
      ]);
      expect(routeResult, isTrue);
    },
  );

  testWidgets(
    'preserves defaultLoadType and defaultLoadBasis when editing an existing custom exercise',
    (tester) async {
      final existing = Exercise(
        id: '223e4567-e89b-42d3-a456-426614174040',
        name: 'Custom Dumbbell Row',
        categoryId: 'back',
        description: 'Single-arm supported row.',
        instructions: const [
          'Brace one hand on the bench.',
          'Row smoothly to the hip.',
        ],
        primaryMuscles: const ['Lats'],
        equipment: const [Equipment.dumbbell, Equipment.bench],
        difficulty: ExerciseDifficulty.intermediate,
        type: ExerciseType.strength,
        source: ExerciseSource.custom,
        ownerUserId: _ownerId,
        defaultLoadType: WorkoutLoadType.mass,
        defaultLoadBasis: WorkoutLoadBasis.perHand,
      );
      final repo = _FakeFormExerciseRepository();
      bool? routeResult;

      await _openInRoute(
        tester,
        repository: repo,
        initialExercise: existing,
        onResult: (value) => routeResult = value,
      );

      await tester.ensureVisible(find.byKey(const Key('custom_exercise_name')));
      await tester.pump();
      await tester.enterText(
        find.byKey(const Key('custom_exercise_name')),
        'Custom Dumbbell Row (Heavy)',
      );

      await _scrollToControl(
        tester,
        find.byKey(const Key('custom_exercise_save')),
      );
      await tester.tap(find.byKey(const Key('custom_exercise_save')));
      await tester.pumpAndSettle();

      expect(repo.updateCalls, 1);
      expect(repo.lastUpdatedExercise?.name, 'Custom Dumbbell Row (Heavy)');
      expect(repo.lastUpdatedExercise?.defaultLoadType, WorkoutLoadType.mass);
      expect(
        repo.lastUpdatedExercise?.defaultLoadBasis,
        WorkoutLoadBasis.perHand,
      );
      expect(routeResult, isTrue);
    },
  );

  testWidgets(
    'recovers cleanly and preserves form entries when updateCustomExercise throws unexpectedly',
    (tester) async {
      final existing = Exercise(
        id: '223e4567-e89b-42d3-a456-426614174041',
        name: 'Custom Overhead Press',
        categoryId: 'shoulders',
        description: 'Strict standing overhead press.',
        instructions: const ['Brace core tightly.', 'Press bar overhead.'],
        primaryMuscles: const ['Front Deltoids'],
        equipment: const [Equipment.barbell],
        difficulty: ExerciseDifficulty.intermediate,
        type: ExerciseType.strength,
        source: ExerciseSource.custom,
        ownerUserId: _ownerId,
      );
      final repo = _FakeFormExerciseRepository(throwOnUpdate: true);

      await _open(tester, repository: repo, initialExercise: existing);

      await tester.ensureVisible(find.byKey(const Key('custom_exercise_name')));
      await tester.pump();
      await tester.enterText(
        find.byKey(const Key('custom_exercise_name')),
        'Custom Overhead Press V2',
      );

      final saveButton = find.byKey(const Key('custom_exercise_save'));
      await _scrollToControl(tester, saveButton);
      await tester.tap(saveButton);
      await tester.pumpAndSettle();

      expect(repo.updateCalls, 1);
      expect(tester.widget<FilledButton>(saveButton).onPressed, isNotNull);
      expect(
        find.text(
          'The exercise could not be saved. Your entries are still here; please retry.',
        ),
        findsOneWidget,
      );
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const Key('custom_exercise_name')),
            )
            .controller!
            .text,
        'Custom Overhead Press V2',
      );
    },
  );

  testWidgets(
    'creates and saves Phase 2 rest duration, default load, canonical muscles, safety tips, and common mistakes',
    (tester) async {
      final repo = _FakeFormExerciseRepository();
      bool? routeResult;

      await _openInRoute(
        tester,
        repository: repo,
        onResult: (value) => routeResult = value,
      );

      await _fillMinimumValidForm(tester);

      // Browse canonical secondary muscles via picker sheet.
      final browseSecondary = find.byKey(const Key('browse_secondary_muscles'));
      await _scrollToControl(tester, browseSecondary);
      await tester.tap(browseSecondary);
      await tester.pumpAndSettle();

      final tricepsChip = find.byKey(const Key('canonical_muscle_triceps'));
      await tester.ensureVisible(tricepsChip);
      await tester.tap(tricepsChip);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('canonical_muscle_picker_apply')));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(InputChip, 'Triceps'), findsOneWidget);

      // Select 90s rest preset and verify formatted preview.
      final restPreset90 = find.byKey(const Key('rest_preset_90'));
      await _scrollToControl(tester, restPreset90);
      await tester.tap(restPreset90);
      await tester.pumpAndSettle();
      expect(find.text('Rest preview: 1m 30s (90s)'), findsOneWidget);

      // Choose default load type = Mass (weight), basis = Per hand.
      await _selectDropdownOption(
        tester,
        const Key('custom_exercise_default_load_type'),
        'Mass (weight)',
      );
      await _selectDropdownOption(
        tester,
        const Key('custom_exercise_default_load_basis'),
        'Per hand',
      );

      // Expand Coaching & safety section and enter safety tip + common mistake.
      final toggleGuidance = find.byKey(const Key('toggle_guidance_section'));
      await _scrollToControl(tester, toggleGuidance);
      await tester.tap(toggleGuidance);
      await tester.pumpAndSettle();

      final addSafetyTip = find.byKey(const Key('add_safety_tip'));
      await _scrollToControl(tester, addSafetyTip);
      await tester.tap(addSafetyTip);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('custom_exercise_safety_tip_1')),
        'Keep wrists stacked over elbows.',
      );

      final addMistake = find.byKey(const Key('add_common_mistake'));
      await _scrollToControl(tester, addMistake);
      await tester.tap(addMistake);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('custom_exercise_common_mistake_1')),
        'Shrugging shoulders toward the ears.',
      );

      final saveButton = find.byKey(const Key('custom_exercise_save'));
      await _scrollToControl(tester, saveButton);
      await tester.tap(saveButton);
      await tester.pumpAndSettle();

      expect(repo.createCalls, 1);
      final draft = repo.lastCreatedDraft!;
      expect(draft.defaultRestSeconds, 90);
      expect(draft.defaultLoadType, WorkoutLoadType.mass);
      expect(draft.defaultLoadBasis, WorkoutLoadBasis.perHand);
      expect(draft.primaryMuscleGroups, [MuscleGroup.chest]);
      expect(draft.secondaryMuscleGroups, [MuscleGroup.triceps]);
      expect(draft.safetyTips, ['Keep wrists stacked over elbows.']);
      expect(draft.commonMistakes, ['Shrugging shoulders toward the ears.']);
      expect(routeResult, isTrue);
    },
  );

  testWidgets(
    'hydrates and updates Phase 2 fields on edit while preserving unknown legacy muscle labels',
    (tester) async {
      final existing = Exercise(
        id: '223e4567-e89b-42d3-a456-426614174051',
        name: 'Custom Squeeze Press',
        categoryId: 'chest',
        description: 'Press dumbbells together over upper chest.',
        instructions: const ['Set shoulder blades.', 'Press steadily.'],
        primaryMuscles: const ['Upper Chest', 'Serratus Anterior'],
        secondaryMuscles: const ['Triceps'],
        primaryMuscleGroups: const [MuscleGroup.upperChest],
        secondaryMuscleGroups: const [MuscleGroup.triceps],
        equipment: const [Equipment.dumbbell, Equipment.bench],
        difficulty: ExerciseDifficulty.intermediate,
        type: ExerciseType.strength,
        source: ExerciseSource.custom,
        ownerUserId: _ownerId,
        defaultLoadType: WorkoutLoadType.mass,
        defaultLoadBasis: WorkoutLoadBasis.perHand,
        defaultRestSeconds: 120,
        safetyTips: const ['Control the descent.'],
        commonMistakes: const ['Flaring elbows excessively.'],
      );
      final repo = _FakeFormExerciseRepository();
      bool? routeResult;

      await _openInRoute(
        tester,
        repository: repo,
        initialExercise: existing,
        onResult: (value) => routeResult = value,
      );

      // Existing legacy label and guidance fields hydrate cleanly.
      expect(
        find.widgetWithText(InputChip, 'Serratus Anterior'),
        findsOneWidget,
      );
      expect(find.text('Rest preview: 2m (120s)'), findsOneWidget);

      // Update rest to 150s and switch load type to Plate count (auto notApplicable basis).
      final restPreset150 = find.byKey(const Key('rest_preset_150'));
      await _scrollToControl(tester, restPreset150);
      await tester.tap(restPreset150);
      await tester.pumpAndSettle();

      await _selectDropdownOption(
        tester,
        const Key('custom_exercise_default_load_type'),
        'Plate count',
      );

      final saveButton = find.byKey(const Key('custom_exercise_save'));
      await _scrollToControl(tester, saveButton);
      await tester.tap(saveButton);
      await tester.pumpAndSettle();

      expect(repo.updateCalls, 1);
      final updated = repo.lastUpdatedExercise!;
      expect(updated.primaryMuscles, ['Upper Chest', 'Serratus Anterior']);
      expect(updated.primaryMuscleGroups, [MuscleGroup.upperChest]);
      expect(updated.secondaryMuscleGroups, [MuscleGroup.triceps]);
      expect(updated.defaultRestSeconds, 150);
      expect(updated.defaultLoadType, WorkoutLoadType.plateCount);
      expect(updated.defaultLoadBasis, WorkoutLoadBasis.notApplicable);
      expect(updated.safetyTips, ['Control the descent.']);
      expect(updated.commonMistakes, ['Flaring elbows excessively.']);
      expect(routeResult, isTrue);
    },
  );

  testWidgets(
    'validates rest duration bounds, rejects primary/secondary muscle overlap, warns on built-in name collision, and reorders steps',
    (tester) async {
      final repo = _FakeFormExerciseRepository();
      bool? routeResult;
      await _openInRoute(
        tester,
        repository: repo,
        onResult: (value) => routeResult = value,
      );

      // Built-in name collision warning appears live without blocking save.
      await tester.enterText(
        find.byKey(const Key('custom_exercise_name')),
        'Barbell Bench Press',
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('custom_exercise_builtin_name_warning')),
        findsOneWidget,
      );

      await tester.enterText(
        find.byKey(const Key('custom_exercise_description')),
        'Custom pressing drill.',
      );

      // Add Chest as primary, then attempt Pectorals (canonical alias) as secondary -> blocked.
      final primaryField = find.byKey(
        const Key('custom_exercise_primary_muscles'),
      );
      await _scrollToControl(tester, primaryField);
      await tester.enterText(primaryField, 'Chest');
      await tester.tap(find.byKey(const Key('add_primary_muscle')));
      await tester.pumpAndSettle();

      final secondaryField = find.byKey(
        const Key('custom_exercise_secondary_muscles'),
      );
      await _scrollToControl(tester, secondaryField);
      await tester.enterText(secondaryField, 'Pectorals');
      await tester.tap(find.byKey(const Key('add_secondary_muscle')));
      await tester.pumpAndSettle();
      expect(
        find.text('“Pectorals” is already listed as a primary muscle.'),
        findsOneWidget,
      );
      await tester.enterText(secondaryField, '');
      await tester.pumpAndSettle();

      // Enter invalid rest (10s) and verify save is blocked.
      final restField = find.byKey(
        const Key('custom_exercise_default_rest_seconds'),
      );
      await _scrollToControl(tester, restField);
      await tester.enterText(restField, '10');

      final step1 = find.byKey(const Key('custom_exercise_instruction_1'));
      await _scrollToControl(tester, step1);
      await tester.enterText(step1, 'First setup cue.');
      final step2 = find.byKey(const Key('custom_exercise_instruction_2'));
      await _scrollToControl(tester, step2);
      await tester.enterText(step2, 'Second press cue.');

      // Reorder step 2 above step 1.
      final moveUp2 = find.byKey(const Key('move_up_instruction_step_2'));
      await _scrollToControl(tester, moveUp2);
      await tester.tap(moveUp2);
      await tester.pumpAndSettle();

      final saveButton = find.byKey(const Key('custom_exercise_save'));
      await _scrollToControl(tester, saveButton);
      await tester.tap(saveButton);
      await tester.pumpAndSettle();
      expect(repo.createCalls, 0);
      expect(
        find.text('Enter a whole number between 15 and 600 seconds.'),
        findsOneWidget,
      );

      // Fix rest to 60s and confirm save succeeds with reordered steps.
      await tester.ensureVisible(restField);
      await tester.pumpAndSettle();
      await tester.enterText(restField, '60');
      await _scrollToControl(tester, saveButton);
      await tester.tap(saveButton);
      await tester.pumpAndSettle();

      expect(repo.createCalls, 1);
      expect(repo.lastCreatedDraft?.defaultRestSeconds, 60);
      expect(repo.lastCreatedDraft?.instructions, [
        'Second press cue.',
        'First setup cue.',
      ]);
      expect(routeResult, isTrue);
    },
  );

  testWidgets(
    'enforces cardio category/type consistency and keeps cardio rest and load defaults null',
    (tester) async {
      final repo = _FakeFormExerciseRepository();
      bool? routeResult;
      await _openInRoute(
        tester,
        repository: repo,
        onResult: (value) => routeResult = value,
      );

      await tester.enterText(
        find.byKey(const Key('custom_exercise_name')),
        'Tempo Air Bike',
      );
      await tester.enterText(
        find.byKey(const Key('custom_exercise_description')),
        'Steady aerobic output.',
      );

      // Selecting Exercise type = Cardio syncs Category to Cardio automatically.
      await _selectDropdownOption(
        tester,
        const Key('custom_exercise_type'),
        'Cardio',
      );
      expect(
        find.byKey(const Key('custom_exercise_cardio_defaults_note')),
        findsOneWidget,
      );

      // Manually switching Exercise type to Bodyweight while Category stays Cardio blocks save.
      await _selectDropdownOption(
        tester,
        const Key('custom_exercise_type'),
        'Bodyweight',
      );
      expect(
        find.byKey(const Key('custom_exercise_cardio_compatibility_error')),
        findsOneWidget,
      );

      final saveButton = find.byKey(const Key('custom_exercise_save'));
      await _scrollToControl(tester, saveButton);
      await tester.tap(saveButton);
      await tester.pumpAndSettle();
      expect(repo.createCalls, 0);

      // Switch Exercise type back to Cardio and save cleanly with null rest/load.
      await tester.ensureVisible(find.byKey(const Key('custom_exercise_type')));
      await tester.pumpAndSettle();
      await _selectDropdownOption(
        tester,
        const Key('custom_exercise_type'),
        'Cardio',
      );
      await _scrollToControl(tester, saveButton);
      await tester.tap(saveButton);
      await tester.pumpAndSettle();

      expect(repo.createCalls, 1);
      expect(repo.lastCreatedDraft?.categoryId, 'cardio');
      expect(repo.lastCreatedDraft?.type, ExerciseType.cardio);
      expect(repo.lastCreatedDraft?.defaultRestSeconds, isNull);
      expect(repo.lastCreatedDraft?.defaultLoadType, isNull);
      expect(repo.lastCreatedDraft?.defaultLoadBasis, isNull);
      expect(routeResult, isTrue);
    },
  );
}

Future<void> _fillBasicAndPrimaryMuscle(WidgetTester tester) async {
  await tester.ensureVisible(find.byKey(const Key('custom_exercise_name')));
  await tester.pump();
  await tester.enterText(
    find.byKey(const Key('custom_exercise_name')),
    'Custom Press Variation',
  );
  await tester.ensureVisible(
    find.byKey(const Key('custom_exercise_description')),
  );
  await tester.pump();
  await tester.enterText(
    find.byKey(const Key('custom_exercise_description')),
    'A controlled pressing movement for upper-body strength.',
  );
  await tester.ensureVisible(
    find.byKey(const Key('custom_exercise_primary_muscles')),
  );
  await tester.pump();
  await tester.enterText(
    find.byKey(const Key('custom_exercise_primary_muscles')),
    'Chest',
  );
}

Future<void> _fillMinimumValidForm(WidgetTester tester) async {
  await _fillBasicAndPrimaryMuscle(tester);
  await tester.ensureVisible(
    find.byKey(const Key('custom_exercise_instruction_1')),
  );
  await tester.pump();
  await tester.enterText(
    find.byKey(const Key('custom_exercise_instruction_1')),
    'Set shoulders down and brace trunk.',
  );
  await tester.ensureVisible(
    find.byKey(const Key('custom_exercise_instruction_2')),
  );
  await tester.pump();
  await tester.enterText(
    find.byKey(const Key('custom_exercise_instruction_2')),
    'Press steadily and return under control.',
  );
}

Future<void> _scrollToControl(WidgetTester tester, Finder target) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
  final scrollView = find.byKey(const Key('exercise_form_scroll'));
  final scrollable = find
      .descendant(of: scrollView, matching: find.byType(Scrollable))
      .first;
  await tester.scrollUntilVisible(target, 200, scrollable: scrollable);
  await Scrollable.ensureVisible(tester.element(target), alignment: 0.5);
  await tester.pumpAndSettle();
  final viewportRect = tester.getRect(scrollView);
  final targetRect = tester.getRect(target);
  expect(targetRect.top, greaterThanOrEqualTo(viewportRect.top - 0.01));
  expect(targetRect.bottom, lessThanOrEqualTo(viewportRect.bottom + 0.01));
}

Future<void> _selectDropdownOption(
  WidgetTester tester,
  Key fieldKey,
  String label,
) async {
  final field = find.byKey(fieldKey);
  await _scrollToControl(tester, field);
  await tester.tap(field);
  await tester.pumpAndSettle();

  final menuListView = find.byType(ListView);
  expect(menuListView, findsOneWidget);
  final menuScrollable = find.descendant(
    of: menuListView,
    matching: find.byWidgetPredicate(
      (widget) =>
          widget is Scrollable && widget.axisDirection == AxisDirection.down,
    ),
  );
  expect(menuScrollable, findsOneWidget);

  final option = find.descendant(of: menuListView, matching: find.text(label));
  if (option.evaluate().isEmpty) {
    await tester.drag(menuScrollable, const Offset(0, 2000));
    await tester.pumpAndSettle();
  }
  if (option.evaluate().isEmpty) {
    await tester.scrollUntilVisible(option, 200, scrollable: menuScrollable);
    await tester.pumpAndSettle();
  }
  expect(option, findsOneWidget);

  await Scrollable.ensureVisible(tester.element(option), alignment: 0.5);
  await tester.pumpAndSettle();

  final menuRect = tester.getRect(menuListView);
  final optionRect = tester.getRect(option);
  expect(optionRect.top, greaterThanOrEqualTo(menuRect.top - 0.01));
  expect(optionRect.bottom, lessThanOrEqualTo(menuRect.bottom + 0.01));

  await tester.tap(option);
  await tester.pumpAndSettle();
  expect(find.byType(ListView), findsNothing);
}

Future<void> _open(
  WidgetTester tester, {
  ExerciseRepository? repository,
  Exercise? initialExercise,
  String? initialCategoryId,
  ThemeMode themeMode = ThemeMode.light,
  double textScale = 1.0,
}) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpWidget(
    ExerciseRepositoryScope(
      repository: repository ?? const LocalExerciseRepository(),
      child: MaterialApp(
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        themeMode: themeMode,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: ExerciseFormPage(
          initialExercise: initialExercise,
          initialCategoryId: initialCategoryId,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _openInRoute(
  WidgetTester tester, {
  required ExerciseRepository repository,
  required ValueChanged<bool?> onResult,
  Exercise? initialExercise,
}) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpWidget(
    ExerciseRepositoryScope(
      repository: repository,
      child: MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: FilledButton(
                onPressed: () async {
                  final result = await Navigator.of(context).push<bool>(
                    MaterialPageRoute<bool>(
                      builder: (_) =>
                          ExerciseFormPage(initialExercise: initialExercise),
                    ),
                  );
                  onResult(result);
                },
                child: const Text('Open form'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open form'));
  await tester.pumpAndSettle();
}

List<String> _suggestionLabels(WidgetTester tester, Key wrapKey) {
  final wrapFinder = find.byKey(wrapKey);
  if (tester.widgetList(wrapFinder).isEmpty) return const <String>[];
  return tester
      .widgetList<ActionChip>(
        find.descendant(of: wrapFinder, matching: find.byType(ActionChip)),
      )
      .map((chip) => (chip.label as Text).data ?? '')
      .toList(growable: false);
}

class _FakeFormExerciseRepository implements ExerciseRepository {
  _FakeFormExerciseRepository({
    this.pendingCreate,
    this.builtInExercises,
    this.throwOnUpdate = false,
  });

  final Completer<ExerciseRepositoryResult<Exercise>>? pendingCreate;
  final List<Exercise>? builtInExercises;
  final bool throwOnUpdate;
  ExerciseDraft? lastCreatedDraft;
  Exercise? lastUpdatedExercise;
  int createCalls = 0;
  int updateCalls = 0;

  @override
  bool get canManageCustomExercises => true;

  @override
  bool canManageExercise(Exercise exercise) =>
      exercise.source == ExerciseSource.custom &&
      exercise.ownerUserId == _ownerId;

  @override
  List<ExerciseCategory> get categories =>
      const LocalExerciseRepository().categories;

  @override
  List<Exercise> getAllBuiltInExercises() =>
      builtInExercises ??
      const LocalExerciseRepository().getAllBuiltInExercises();

  @override
  List<Exercise> getBuiltInExercisesByCategory(String categoryId) =>
      builtInExercises == null
      ? const LocalExerciseRepository().getBuiltInExercisesByCategory(
          categoryId,
        )
      : builtInExercises!
            .where((exercise) => exercise.categoryId == categoryId)
            .toList(growable: false);

  @override
  Exercise? getBuiltInExerciseById(String exerciseId) {
    if (builtInExercises == null) {
      return const LocalExerciseRepository().getBuiltInExerciseById(exerciseId);
    }
    for (final exercise in builtInExercises!) {
      if (exercise.id == exerciseId) return exercise;
    }
    return null;
  }

  @override
  Future<ExerciseRepositoryResult<Exercise?>> getExerciseById(
    String exerciseId,
  ) async => const ExerciseRepositorySuccess(null);

  @override
  Future<ExerciseRepositoryResult<List<Exercise>>> getCustomExercises() async =>
      const ExerciseRepositorySuccess([]);

  @override
  Future<ExerciseRepositoryResult<Exercise>> createCustomExercise(
    ExerciseDraft draft,
  ) async {
    createCalls++;
    lastCreatedDraft = draft;
    if (pendingCreate != null) return pendingCreate!.future;
    return ExerciseRepositorySuccess(
      Exercise(
        id: '223e4567-e89b-42d3-a456-426614174099',
        name: draft.name,
        categoryId: draft.categoryId,
        description: draft.description,
        instructions: draft.instructions,
        primaryMuscles: draft.primaryMuscles,
        secondaryMuscles: draft.secondaryMuscles,
        primaryMuscleGroups: draft.primaryMuscleGroups,
        secondaryMuscleGroups: draft.secondaryMuscleGroups,
        equipment: draft.equipment,
        difficulty: draft.difficulty,
        type: draft.type,
        source: ExerciseSource.custom,
        ownerUserId: _ownerId,
        defaultLoadType: draft.defaultLoadType,
        defaultLoadBasis: draft.defaultLoadBasis,
        defaultRestSeconds: draft.defaultRestSeconds,
        safetyTips: draft.safetyTips,
        commonMistakes: draft.commonMistakes,
      ),
    );
  }

  @override
  Future<ExerciseRepositoryResult<Exercise>> updateCustomExercise(
    Exercise exercise,
  ) async {
    updateCalls++;
    if (throwOnUpdate) {
      throw StateError('simulated unexpected update error');
    }
    lastUpdatedExercise = exercise;
    return ExerciseRepositorySuccess(exercise);
  }

  @override
  Future<ExerciseRepositoryResult<void>> deleteCustomExercise(
    String id,
  ) async => const ExerciseRepositorySuccess(null);
}

const _ownerId = '123e4567-e89b-42d3-a456-426614174000';
