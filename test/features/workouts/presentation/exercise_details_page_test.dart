import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/core/constants/app_spacing.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/workouts/data/exercise_repository.dart';
import 'package:fittrack/features/workouts/domain/exercise.dart';
import 'package:fittrack/features/workouts/domain/exercise_category.dart';
import 'package:fittrack/features/workouts/domain/exercise_repository.dart';
import 'package:fittrack/features/workouts/presentation/exercise_details_page.dart';
import 'package:fittrack/features/workouts/presentation/exercise_repository_scope.dart';
import 'package:fittrack/features/workouts/presentation/workouts_page.dart';

void main() {
  testWidgets(
    'displays offline built-in details, sections, and ordered steps',
    (tester) async {
      await _openDetails(tester, 'barbell_curl');

      expect(find.byKey(const Key('exercise_details_name')), findsOneWidget);
      expect(find.text('Primary muscles'), findsOneWidget);
      expect(find.text('Secondary muscles'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('exercise_primary_muscles')),
          matching: find.text('Biceps'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('exercise_secondary_muscles')),
          matching: find.text('Brachialis, Forearms'),
        ),
        findsOneWidget,
      );
      expect(find.text('Barbell'), findsOneWidget);
      expect(find.text('Beginner'), findsOneWidget);
      expect(find.text('Strength'), findsOneWidget);
      expect(find.text('Built-in'), findsOneWidget);
      expect(find.text('Instructions'), findsOneWidget);
      for (var index = 1; index <= 3; index++) {
        expect(find.byKey(Key('exercise_instruction_$index')), findsOneWidget);
      }
      final first = tester.getTopLeft(
        find.byKey(const Key('exercise_instruction_1')),
      );
      final second = tester.getTopLeft(
        find.byKey(const Key('exercise_instruction_2')),
      );
      final third = tester.getTopLeft(
        find.byKey(const Key('exercise_instruction_3')),
      );
      expect(first.dy, lessThan(second.dy));
      expect(second.dy, lessThan(third.dy));
    },
  );

  testWidgets('opens from the library and back preserves query and category', (
    tester,
  ) async {
    await _openLibraryWithDetails(tester);
    final search = find.byKey(const Key('exercise_search_field'));
    await tester.enterText(search, 'curl');
    await _pumpSettleSafe(tester);
    final bicepsChip = find.byKey(const Key('exercise_category_biceps'));
    await tester.ensureVisible(bicepsChip);
    await _pumpSettleSafe(tester);
    await tester.tap(bicepsChip);
    await _pumpSettleSafe(tester);
    final barbellCurlItem = find.byKey(const Key('exercise_item_barbell_curl'));
    await tester.scrollUntilVisible(
      barbellCurlItem,
      200,
      scrollable: find
          .descendant(
            of: find.byKey(const Key('exercise_library_scroll')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.ensureVisible(barbellCurlItem);
    await _pumpSettleSafe(tester);
    await tester.tap(barbellCurlItem);
    await _pumpSettleSafe(tester);
    expect(find.byKey(const Key('exercise_details_name')), findsOneWidget);

    await tester.pageBack();
    await _pumpUntilRemoved(
      tester,
      find.byKey(const Key('exercise_details_name')),
      reason: 'Exercise details route did not finish popping after pageBack.',
    );
    expect(find.byKey(const Key('exercise_details_name')), findsNothing);

    final libraryScrollable = find.descendant(
      of: find.byKey(const Key('exercise_library_scroll')),
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is Scrollable && widget.axisDirection == AxisDirection.down,
      ),
    );
    final libraryScrollPosition = tester
        .state<ScrollableState>(libraryScrollable.first)
        .position;
    if (libraryScrollPosition.pixels > 0) {
      libraryScrollPosition.jumpTo(0);
      await tester.pump();
    }

    expect(tester.widget<TextField>(search).controller!.text, 'curl');
    expect(tester.widget<FilterChip>(bicepsChip).selected, isTrue);
    final barbellCurlName = find.byKey(const Key('exercise_name_barbell_curl'));
    await tester.scrollUntilVisible(
      barbellCurlName,
      200,
      scrollable: libraryScrollable.first,
    );
    expect(barbellCurlName, findsOneWidget);
  });

  testWidgets('shows bodyweight label when no equipment is required', (
    tester,
  ) async {
    await _openDetails(tester, 'push_up');
    expect(find.text('No equipment required'), findsOneWidget);
  });

  testWidgets('detail attributes fit a narrow viewport with enlarged text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await _openDetails(tester, 'barbell_curl', textScale: 2);

    expect(find.text('Difficulty'), findsOneWidget);
    expect(find.text('Beginner'), findsOneWidget);
    expect(find.text('Exercise type'), findsOneWidget);
    expect(find.text('Strength'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('custom edit and delete controls require matching ownership', (
    tester,
  ) async {
    final custom = Exercise(
      id: '223e4567-e89b-42d3-a456-426614174001',
      name: 'My Exercise',
      categoryId: 'chest',
      description: 'Saved custom exercise.',
      instructions: const ['Set up.', 'Move with control.'],
      primaryMuscles: const ['Chest'],
      difficulty: ExerciseDifficulty.beginner,
      type: ExerciseType.strength,
      source: ExerciseSource.custom,
      ownerUserId: _ownerId,
    );
    await _openDetails(
      tester,
      custom.id,
      repository: _FakeExerciseRepository(exercise: custom, ownsExercise: true),
    );
    expect(find.text('Saved custom exercise.'), findsOneWidget);
    expect(find.text('Custom'), findsOneWidget);
    expect(find.byKey(const Key('edit_custom_exercise')), findsOneWidget);
    expect(find.byKey(const Key('delete_custom_exercise')), findsOneWidget);

    await _openDetails(
      tester,
      custom.id,
      repository: _FakeExerciseRepository(exercise: custom),
    );
    expect(find.byKey(const Key('edit_custom_exercise')), findsNothing);
    expect(find.byKey(const Key('delete_custom_exercise')), findsNothing);
  });

  testWidgets('invalid and missing exercise IDs show safe empty states', (
    tester,
  ) async {
    final fake = _FakeExerciseRepository();
    await _openDetails(tester, 'not a valid id', repository: fake);
    expect(find.text('This exercise identifier is invalid.'), findsOneWidget);
    expect(fake.lookupCount, 0);

    await _openDetails(tester, 'missing_exercise', repository: fake);
    expect(find.text('Exercise not found'), findsOneWidget);
  });

  testWidgets('long instruction content remains scrollable in both themes', (
    tester,
  ) async {
    final longExercise = Exercise(
      id: 'long_exercise',
      name: 'Long Exercise',
      categoryId: 'chest',
      description: List.filled(18, 'Detailed exercise background').join(' '),
      instructions: [
        for (var step = 1; step <= 8; step++)
          'Step $step: ${List.filled(14, 'Detailed movement instruction').join(' ')}',
        'Finish the movement.',
      ],
      primaryMuscles: const ['Chest'],
      difficulty: ExerciseDifficulty.beginner,
      type: ExerciseType.bodyweight,
      source: ExerciseSource.builtIn,
    );
    for (final brightness in [Brightness.light, Brightness.dark]) {
      await _openDetails(
        tester,
        'long_exercise',
        repository: _FakeExerciseRepository(exercise: longExercise),
        themeMode: brightness == Brightness.dark
            ? ThemeMode.dark
            : ThemeMode.light,
      );
      expect(find.byKey(const Key('exercise_details_scroll')), findsOneWidget);
      expect(find.byKey(const Key('exercise_details_name')), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(
        Theme.of(tester.element(find.byKey(const Key('exercise_details_name'))))
            .brightness,
        brightness,
      );
      await tester.drag(
        find.byKey(const Key('exercise_details_scroll')),
        const Offset(0, -1000),
      );
      await _pumpSettleSafe(tester);
      expect(find.text('Finish the movement.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('repository failure is sanitized and retryable', (tester) async {
    final fake = _FakeExerciseRepository(fail: true);
    await _openDetails(tester, 'missing_exercise', repository: fake);
    expect(find.text('Exercise details unavailable'), findsOneWidget);
    expect(
      find.textContaining('Check your connection and retry.'),
      findsOneWidget,
    );
    expect(find.text('private database detail'), findsNothing);
    await tester.tap(find.text('Retry'));
    await _pumpSettleSafe(tester);
    expect(fake.lookupCount, 2);
  });

  testWidgets(
    'displays representative barbell bench press details and catalog steps',
    (tester) async {
      final catalogBench = const LocalExerciseRepository()
          .getBuiltInExerciseById('barbell_bench_press')!;
      await _openDetails(tester, 'barbell_bench_press');

      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('Exercise details'),
        ),
        findsOneWidget,
      );
      expect(
        tester
            .widget<Text>(find.byKey(const Key('exercise_details_name')))
            .data,
        'Barbell Bench Press',
      );
      // Exercise name is not duplicated inside the AppBar.
      expect(find.text('Barbell Bench Press'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('exercise_details_category')),
          matching: find.text('Chest'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('exercise_details_source')),
          matching: find.text('Built-in'),
        ),
        findsOneWidget,
      );
      expect(find.text('Intermediate'), findsOneWidget);
      expect(find.text('Strength'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('exercise_primary_muscles')),
          matching: find.text('Chest'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('exercise_secondary_muscles')),
          matching: find.text('Triceps, Front Deltoids'),
        ),
        findsOneWidget,
      );
      expect(find.text('Barbell'), findsOneWidget);
      expect(find.text('Bench'), findsOneWidget);

      for (var i = 0; i < catalogBench.instructions.length; i++) {
        final stepFinder = find.byKey(Key('exercise_instruction_${i + 1}'));
        expect(stepFinder, findsOneWidget);
        expect(
          find.descendant(
            of: stepFinder,
            matching: find.text(catalogBench.instructions[i]),
          ),
          findsOneWidget,
        );
      }
      expect(
        find.byKey(
          Key('exercise_instruction_${catalogBench.instructions.length + 1}'),
        ),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'adapts difficulty and exercise type attributes across viewports and text scales',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;

      final adaptiveExercise = Exercise(
        id: 'adaptive_test_exercise',
        name: 'Single-Leg Bulgarian Split Squat Bodyweight Progression',
        categoryId: 'legs',
        description:
            'A challenging single-leg movement with longer attribute labels.',
        instructions: const ['Set up beside a bench.', 'Lower under control.'],
        primaryMuscles: const ['Quadriceps'],
        secondaryMuscles: const ['Glutes'],
        equipment: const [Equipment.none],
        difficulty: ExerciseDifficulty.intermediate,
        type: ExerciseType.bodyweight,
        source: ExerciseSource.builtIn,
      );

      const cases = <({double width, double textScale, bool expectTwoColumns})>[
        (width: 320, textScale: 1.0, expectTwoColumns: false),
        (width: 320, textScale: 1.5, expectTwoColumns: false),
        (width: 320, textScale: 2.0, expectTwoColumns: false),
        (width: 390, textScale: 1.0, expectTwoColumns: true),
        (width: 390, textScale: 1.5, expectTwoColumns: false),
        (width: 390, textScale: 2.0, expectTwoColumns: false),
        (width: 720, textScale: 1.0, expectTwoColumns: true),
        (width: 720, textScale: 1.5, expectTwoColumns: true),
        (width: 720, textScale: 2.0, expectTwoColumns: true),
        (width: 1024, textScale: 1.0, expectTwoColumns: true),
        (width: 1024, textScale: 2.0, expectTwoColumns: true),
      ];

      final fake = _FakeExerciseRepository(exercise: adaptiveExercise);
      for (final testCase in cases) {
        tester.view.physicalSize = Size(testCase.width, 900);
        await _openDetails(
          tester,
          adaptiveExercise.id,
          repository: fake,
          textScale: testCase.textScale,
        );

        expect(find.text('Intermediate'), findsOneWidget);
        expect(find.text('Bodyweight'), findsOneWidget);
        expect(tester.takeException(), isNull);

        final difficultyPos = tester.getTopLeft(find.text('Difficulty'));
        final typePos = tester.getTopLeft(find.text('Exercise type'));

        if (testCase.expectTwoColumns) {
          expect(
            find.byKey(const Key('exercise_attributes_two_column')),
            findsOneWidget,
          );
          expect(difficultyPos.dy, closeTo(typePos.dy, 1.0));
          expect(difficultyPos.dx, lessThan(typePos.dx));
          final containerRect = tester.getRect(
            find.byKey(const Key('exercise_attributes_two_column')),
          );
          expect(
            containerRect.width,
            lessThanOrEqualTo(AppSizes.pageContentReading + 0.01),
          );
        } else {
          expect(
            find.byKey(const Key('exercise_attributes_stacked')),
            findsOneWidget,
          );
          expect(difficultyPos.dy, lessThan(typePos.dy));
          expect(difficultyPos.dx, closeTo(typePos.dx, 1.0));
        }
      }
    },
  );

  testWidgets(
    'scales double-digit instruction badges at 2.0x text scale without trailing padding',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1;

      final multiStepExercise = Exercise(
        id: 'multi_step_exercise',
        name: 'Twelve Step Complex',
        categoryId: 'full_body',
        description: 'Structured multi-step movement sequence.',
        instructions: [
          for (var i = 1; i <= 11; i++) 'Complete phase $i under control.',
          'Hold the final lockout cleanly before lowering the bar back down to the rack with steady breathing.',
        ],
        primaryMuscles: const ['Quadriceps'],
        difficulty: ExerciseDifficulty.intermediate,
        type: ExerciseType.strength,
        source: ExerciseSource.builtIn,
      );

      await _openDetails(
        tester,
        multiStepExercise.id,
        repository: _FakeExerciseRepository(exercise: multiStepExercise),
        textScale: 2.0,
      );

      await tester.scrollUntilVisible(
        find.byKey(const Key('exercise_instruction_12')),
        200,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('exercise_details_scroll')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await _pumpSettleSafe(tester);

      expect(find.byKey(const Key('exercise_instruction_10')), findsOneWidget);
      expect(find.byKey(const Key('exercise_instruction_12')), findsOneWidget);
      expect(find.text('10'), findsOneWidget);
      expect(find.text('12'), findsOneWidget);
      expect(
        find.textContaining('Hold the final lockout cleanly'),
        findsOneWidget,
      );
      expect(
        tester.getRect(find.byKey(const Key('exercise_instruction_10'))).right,
        lessThanOrEqualTo(390.01),
      );
      expect(
        tester.getRect(find.byKey(const Key('exercise_instruction_12'))).right,
        lessThanOrEqualTo(390.01),
      );
      expect(tester.takeException(), isNull);

      final firstStepPadding = tester.widget<Padding>(
        find
            .descendant(
              of: find.byKey(const Key('exercise_instruction_1')),
              matching: find.byType(Padding),
            )
            .first,
      );
      expect(
        firstStepPadding.padding,
        const EdgeInsets.only(bottom: AppSpacing.md),
      );

      final lastStepPadding = tester.widget<Padding>(
        find
            .descendant(
              of: find.byKey(const Key('exercise_instruction_12')),
              matching: find.byType(Padding),
            )
            .first,
      );
      expect(lastStepPadding.padding, EdgeInsets.zero);
    },
  );

  testWidgets('differentiates built-in and custom source presentation', (
    tester,
  ) async {
    await _openDetails(tester, 'barbell_bench_press');
    final builtInSource = find.byKey(const Key('exercise_details_source'));
    expect(builtInSource, findsOneWidget);
    expect(
      find.descendant(of: builtInSource, matching: find.text('Built-in')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: builtInSource, matching: find.byType(DecoratedBox)),
      findsNothing,
    );

    final custom = Exercise(
      id: '223e4567-e89b-42d3-a456-426614174002',
      name: 'Custom Incline Press',
      categoryId: 'chest',
      description: 'Saved custom chest exercise.',
      instructions: const ['Set bench angle.', 'Press evenly.'],
      primaryMuscles: const ['Chest'],
      difficulty: ExerciseDifficulty.intermediate,
      type: ExerciseType.strength,
      source: ExerciseSource.custom,
      ownerUserId: _ownerId,
    );
    await _openDetails(
      tester,
      custom.id,
      repository: _FakeExerciseRepository(exercise: custom, ownsExercise: true),
    );
    final customSource = find.byKey(const Key('exercise_details_source'));
    expect(customSource, findsOneWidget);
    final badgeBox = tester.widget<DecoratedBox>(
      find.descendant(of: customSource, matching: find.byType(DecoratedBox)),
    );
    final decoration = badgeBox.decoration as BoxDecoration;
    final theme = Theme.of(tester.element(customSource));
    expect(decoration.color, theme.colorScheme.tertiaryContainer);
    expect(decoration.borderRadius, BorderRadius.circular(AppRadii.compact));
  });

  testWidgets(
    'exposes semantic headings, grouped instruction steps, and no duplicate category icon label',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        final bench = const LocalExerciseRepository().getBuiltInExerciseById(
          'barbell_bench_press',
        )!;
        final custom = Exercise(
          id: '223e4567-e89b-42d3-a456-426614174003',
          name: bench.name,
          categoryId: bench.categoryId,
          description: bench.description,
          instructions: bench.instructions,
          primaryMuscles: bench.primaryMuscles,
          secondaryMuscles: bench.secondaryMuscles,
          equipment: bench.equipment,
          difficulty: bench.difficulty,
          type: bench.type,
          source: ExerciseSource.custom,
          ownerUserId: _ownerId,
        );
        await _openDetails(
          tester,
          custom.id,
          repository: _FakeExerciseRepository(
            exercise: custom,
            ownsExercise: true,
          ),
        );

        expect(
          tester
              .getSemantics(find.byKey(const Key('exercise_details_name')))
              .getSemanticsData()
              .flagsCollection
              .isHeader,
          isTrue,
        );
        for (final heading in [
          'About this exercise',
          'Muscles worked',
          'Equipment',
          'Instructions',
          'Primary muscles',
          'Secondary muscles',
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

        expect(find.bySemanticsLabel('Chest category'), findsNothing);
        expect(find.bySemanticsLabel('1'), findsNothing);

        final step1SemanticsFinder = find
            .descendant(
              of: find.byKey(const Key('exercise_instruction_1')),
              matching: find.byType(Semantics),
            )
            .first;
        final step1Semantics = tester
            .getSemantics(step1SemanticsFinder)
            .getSemanticsData();
        expect(step1Semantics.label, 'Step 1: ${bench.instructions.first}');

        final editButton = find.byKey(const Key('edit_custom_exercise'));
        final deleteButton = find.byKey(const Key('delete_custom_exercise'));
        expect(find.byTooltip('Edit custom exercise'), findsOneWidget);
        expect(find.byTooltip('Delete custom exercise'), findsOneWidget);
        expect(
          tester.getSize(editButton).width,
          greaterThanOrEqualTo(AppSizes.minimumTapTarget),
        );
        expect(
          tester.getSize(editButton).height,
          greaterThanOrEqualTo(AppSizes.minimumTapTarget),
        );
        expect(
          tester.getSize(deleteButton).width,
          greaterThanOrEqualTo(AppSizes.minimumTapTarget),
        );
        expect(
          tester.getSize(deleteButton).height,
          greaterThanOrEqualTo(AppSizes.minimumTapTarget),
        );
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'omits secondary muscles when empty and uses compact no-equipment row',
    (tester) async {
      await _openDetails(tester, 'leg_extension');
      expect(find.byKey(const Key('exercise_primary_muscles')), findsOneWidget);
      expect(find.text('Quadriceps'), findsOneWidget);
      expect(find.byKey(const Key('exercise_secondary_muscles')), findsNothing);
      expect(find.text('Secondary muscles'), findsNothing);
      expect(find.text('None listed'), findsNothing);

      await _openDetails(tester, 'push_up');
      expect(find.text('No equipment required'), findsOneWidget);
      expect(find.byType(ListTile), findsNothing);
      expect(tester.takeException(), isNull);

      final emptyEquipmentExercise = Exercise(
        id: 'empty_equipment_exercise',
        name: 'Shadow Boxing',
        categoryId: 'cardio',
        description: 'Aerobic boxing conditioning without equipment.',
        instructions: const [
          'Adopt a balanced stance.',
          'Throw controlled combinations.',
        ],
        primaryMuscles: const ['Shoulders'],
        difficulty: ExerciseDifficulty.beginner,
        type: ExerciseType.cardio,
        source: ExerciseSource.builtIn,
      );
      await _openDetails(
        tester,
        emptyEquipmentExercise.id,
        repository: _FakeExerciseRepository(exercise: emptyEquipmentExercise),
      );
      expect(find.text('No equipment required'), findsOneWidget);
      expect(find.byType(ListTile), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'displays custom cardio exercise cleanly when optional muscles, equipment, and instructions are empty',
    (tester) async {
      final minimalCardio = Exercise(
        id: '223e4567-e89b-42d3-a456-426614174077',
        name: 'Easy Tempo Jog',
        categoryId: 'cardio',
        description: 'Relaxed aerobic run.',
        instructions: const [],
        primaryMuscles: const [],
        secondaryMuscles: const [],
        equipment: const [],
        difficulty: ExerciseDifficulty.beginner,
        type: ExerciseType.cardio,
        source: ExerciseSource.custom,
        ownerUserId: _ownerId,
      );

      await _openDetails(
        tester,
        minimalCardio.id,
        repository: _FakeExerciseRepository(
          exercise: minimalCardio,
          ownsExercise: true,
        ),
      );

      expect(find.text('Easy Tempo Jog'), findsOneWidget);
      expect(find.text('None listed'), findsOneWidget);
      expect(find.text('No equipment required'), findsOneWidget);
      expect(find.text('No instructions listed'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('reloads when exerciseId changes in place', (tester) async {
    Future<void> pumpExercise(String id) async {
      await tester.pumpWidget(
        ExerciseRepositoryScope(
          repository: const LocalExerciseRepository(),
          child: MaterialApp(
            theme: AppTheme.light,
            home: ExerciseDetailsPage(exerciseId: id),
          ),
        ),
      );
      await _pumpSettleSafe(tester);
    }

    await pumpExercise('barbell_bench_press');
    expect(find.text('Barbell Bench Press'), findsOneWidget);

    await pumpExercise('barbell_curl');
    expect(find.text('Barbell Curl'), findsOneWidget);
    expect(find.text('Barbell Bench Press'), findsNothing);

    await pumpExercise('missing_exercise');
    expect(find.text('Exercise not found'), findsOneWidget);

    await pumpExercise('not a valid id');
    expect(find.text('This exercise identifier is invalid.'), findsOneWidget);
  });

  testWidgets(
    'ExerciseDetailsPage returns true on back after edit, true on delete, and null when unmodified',
    (tester) async {
      final base = Exercise(
        id: '223e4567-e89b-42d3-a456-426614174001',
        name: 'My Exercise',
        categoryId: 'chest',
        description: 'Saved custom exercise.',
        instructions: const ['Set up.', 'Move with control.'],
        primaryMuscles: const ['Chest'],
        difficulty: ExerciseDifficulty.beginner,
        type: ExerciseType.strength,
        source: ExerciseSource.custom,
        ownerUserId: _ownerId,
      );
      final repo = _EditableExerciseRepository(initial: base);
      bool? popResult = false;

      Future<void> pushDetails() async {
        popResult = false;
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(
          ExerciseRepositoryScope(
            repository: repo,
            child: MaterialApp(
              theme: AppTheme.light,
              home: Builder(
                builder: (context) => Scaffold(
                  body: TextButton(
                    key: const Key('open_details'),
                    onPressed: () async {
                      popResult = await Navigator.of(context).push<bool>(
                        MaterialPageRoute<bool>(
                          builder: (_) =>
                              ExerciseDetailsPage(exerciseId: base.id),
                        ),
                      );
                    },
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.byKey(const Key('open_details')));
        await _pumpSettleSafe(tester);
      }

      // 1. Unmodified exit returns null.
      await pushDetails();
      await tester.binding.handlePopRoute();
      await _pumpSettleSafe(tester);
      expect(popResult, isNull);

      // 2. Editing and returning via back navigation returns true.
      await pushDetails();
      await tester.tap(find.byKey(const Key('edit_custom_exercise')));
      await _pumpSettleSafe(tester);
      await tester.enterText(
        find.byKey(const Key('custom_exercise_name')),
        'Updated Exercise',
      );
      FocusManager.instance.primaryFocus?.unfocus();
      await _pumpSettleSafe(tester);
      final formScrollView = find.byKey(const Key('exercise_form_scroll'));
      final formScrollable = find.descendant(
        of: formScrollView,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Scrollable &&
              widget.axisDirection == AxisDirection.down,
        ),
      );
      final saveButton = find.byKey(const Key('custom_exercise_save'));
      await tester.scrollUntilVisible(
        saveButton,
        200,
        scrollable: formScrollable.first,
      );
      await _pumpSettleSafe(tester);
      await tester.tap(saveButton);
      await _pumpUntilRemoved(
        tester,
        formScrollView,
        reason: 'Edit form route did not finish popping after save.',
      );
      expect(find.byKey(const Key('exercise_form_scroll')), findsNothing);
      final detailsName = find.byKey(const Key('exercise_details_name'));
      expect(detailsName, findsOneWidget);
      expect(tester.widget<Text>(detailsName).data, 'Updated Exercise');

      await tester.binding.handlePopRoute();
      await _pumpSettleSafe(tester);
      expect(popResult, isTrue);

      // 3. Deleting returns true.
      await pushDetails();
      await tester.tap(find.byKey(const Key('delete_custom_exercise')));
      await _pumpSettleSafe(tester);
      await tester.tap(find.byKey(const Key('confirm_delete_custom_exercise')));
      await _pumpSettleSafe(tester);
      expect(popResult, isTrue);
      expect(repo.current, isNull);
    },
  );

  testWidgets(
    'displays safety tips and common mistakes when populated and omits them when empty',
    (tester) async {
      await _openDetails(tester, 'barbell_bench_press');
      final scroll = find
          .descendant(
            of: find.byKey(const Key('exercise_details_scroll')),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.byKey(const Key('exercise_safety_tips_section')),
        200,
        scrollable: scroll,
      );
      await _pumpSettleSafe(tester);
      expect(
        find.byKey(const Key('exercise_safety_tips_section')),
        findsOneWidget,
      );
      expect(find.text('Safety tips'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byKey(const Key('exercise_common_mistakes_section')),
        200,
        scrollable: scroll,
      );
      await _pumpSettleSafe(tester);
      expect(
        find.byKey(const Key('exercise_common_mistakes_section')),
        findsOneWidget,
      );
      expect(find.text('Common mistakes'), findsOneWidget);

      final emptyGuidance = Exercise(
        id: '223e4567-e89b-42d3-a456-426614174088',
        name: 'Simple Mobility Stretch',
        categoryId: 'core',
        description: 'Basic stretch without guidance lists.',
        instructions: const [
          'Set up in a comfortable neutral stance.',
          'Hold with steady breathing.',
        ],
        primaryMuscles: const ['Core'],
        difficulty: ExerciseDifficulty.beginner,
        type: ExerciseType.bodyweight,
        source: ExerciseSource.custom,
        ownerUserId: _ownerId,
      );
      await _openDetails(
        tester,
        emptyGuidance.id,
        repository: _FakeExerciseRepository(exercise: emptyGuidance),
      );
      expect(
        find.byKey(const Key('exercise_safety_tips_section')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('exercise_common_mistakes_section')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'displays interactive anatomy map, recommended rest, and default load for strength exercises while omitting rest for cardio',
    (tester) async {
      await _openDetails(tester, 'barbell_bench_press');

      expect(find.byKey(const Key('exercise_anatomy_section')), findsOneWidget);
      expect(find.byKey(const Key('muscle_anatomy_map')), findsOneWidget);
      expect(find.byKey(const Key('anatomy_painter_front')), findsOneWidget);
      expect(
        find.byKey(const Key('exercise_default_rest_section')),
        findsOneWidget,
      );
      expect(
        tester
            .widget<Text>(find.byKey(const Key('exercise_default_rest_value')))
            .data,
        '2m 45s',
      );
      expect(
        find.byKey(const Key('exercise_default_load_section')),
        findsOneWidget,
      );
      expect(
        tester
            .widget<Text>(find.byKey(const Key('exercise_default_load_value')))
            .data,
        'Mass · Total load',
      );

      // Cardio exercise must never display strength rest duration or default load setup.
      await _openDetails(tester, 'stationary_bike');
      expect(find.byKey(const Key('exercise_anatomy_section')), findsOneWidget);
      expect(
        find.byKey(const Key('exercise_default_rest_section')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('exercise_default_load_section')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'omits anatomy section when no muscles are listed and handles legacy free-text custom muscles gracefully',
    (tester) async {
      final minimalCardio = Exercise(
        id: '223e4567-e89b-42d3-a456-426614174091',
        name: 'Outdoor Easy Walk',
        categoryId: 'cardio',
        description: 'Light recovery walk.',
        instructions: const ['Walk at an easy pace.'],
        primaryMuscles: const [],
        secondaryMuscles: const [],
        difficulty: ExerciseDifficulty.beginner,
        type: ExerciseType.cardio,
        source: ExerciseSource.custom,
        ownerUserId: _ownerId,
      );

      await _openDetails(
        tester,
        minimalCardio.id,
        repository: _FakeExerciseRepository(exercise: minimalCardio),
      );
      expect(find.byKey(const Key('exercise_anatomy_section')), findsNothing);
      expect(
        find.byKey(const Key('exercise_default_rest_section')),
        findsNothing,
      );

      final legacyCustom = Exercise(
        id: '223e4567-e89b-42d3-a456-426614174092',
        name: 'Legacy Push Variation',
        categoryId: 'chest',
        description: 'Legacy custom exercise with unknown free-text muscle.',
        instructions: const [
          'Set your shoulder blades and grip evenly.',
          'Press with steady control.',
        ],
        primaryMuscles: const ['Chest', 'Serratus Anterior'],
        secondaryMuscles: const ['Triceps'],
        difficulty: ExerciseDifficulty.intermediate,
        type: ExerciseType.strength,
        source: ExerciseSource.custom,
        ownerUserId: _ownerId,
      );

      await _openDetails(
        tester,
        legacyCustom.id,
        repository: _FakeExerciseRepository(exercise: legacyCustom),
      );
      expect(find.byKey(const Key('exercise_anatomy_section')), findsOneWidget);
      expect(
        find.byKey(const Key('anatomy_unmapped_muscles_note')),
        findsOneWidget,
      );
      expect(find.textContaining('Serratus Anterior'), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Phase 4 ExerciseDetailsPage survives 320px width and 2.0x text scale in light and dark themes',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      for (final mode in [ThemeMode.light, ThemeMode.dark]) {
        await _openDetails(
          tester,
          'barbell_bench_press',
          themeMode: mode,
          textScale: 2.0,
        );
        expect(
          find.byKey(const Key('exercise_details_name')),
          findsOneWidget,
        );
        expect(find.text('Difficulty'), findsOneWidget);
        expect(find.text('Intermediate'), findsOneWidget);
        expect(find.text('Exercise type'), findsOneWidget);
        expect(find.text('Strength'), findsOneWidget);
        expect(
          find.byKey(const Key('exercise_illustration_section')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('exercise_illustration_offline_badge')),
          findsOneWidget,
        );
        expect(find.text('Offline movement diagram'), findsOneWidget);
        expect(
          tester
              .getRect(
                find.byKey(const Key('exercise_illustration_offline_badge')),
              )
              .right,
          lessThanOrEqualTo(320.01),
        );
        expect(
          find.byKey(const Key('exercise_anatomy_section')),
          findsOneWidget,
        );
        expect(
          tester.getRect(find.byKey(const Key('anatomy_view_front'))).right,
          lessThanOrEqualTo(320.01),
        );
        expect(
          find.byKey(const Key('exercise_default_rest_section')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      }
    },
  );
}

Future<void> _openDetails(
  WidgetTester tester,
  String id, {
  ExerciseRepository? repository,
  ThemeMode themeMode = ThemeMode.light,
  double textScale = 1,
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
        home: Builder(
          builder: (context) =>
              Scaffold(body: ExerciseDetailsPage(exerciseId: id)),
        ),
      ),
    ),
  );
  await _pumpSettleSafe(tester);
}

Future<void> _openLibraryWithDetails(WidgetTester tester) async {
  await tester.pumpWidget(
    ExerciseRepositoryScope(
      repository: const LocalExerciseRepository(),
      child: MaterialApp(
        theme: AppTheme.light,
        home: Builder(
          builder: (context) => Scaffold(
            body: WorkoutsPage(
              onExerciseSelected: (exercise) {
                return Navigator.of(context).push<bool>(
                  MaterialPageRoute<bool>(
                    builder: (_) =>
                        ExerciseDetailsPage(exerciseId: exercise.id),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    ),
  );
  await _pumpSettleSafe(tester);
}

class _FakeExerciseRepository implements ExerciseRepository {
  _FakeExerciseRepository({
    this.exercise,
    this.fail = false,
    this.ownsExercise = false,
  });

  final Exercise? exercise;
  final bool fail;
  final bool ownsExercise;
  int lookupCount = 0;

  @override
  bool get canManageCustomExercises => ownsExercise;

  @override
  bool canManageExercise(Exercise exercise) =>
      ownsExercise &&
      exercise.source == ExerciseSource.custom &&
      exercise.ownerUserId == _ownerId;

  @override
  List<ExerciseCategory> get categories =>
      const LocalExerciseRepository().categories;

  @override
  List<Exercise> getAllBuiltInExercises() =>
      const LocalExerciseRepository().getAllBuiltInExercises();

  @override
  List<Exercise> getBuiltInExercisesByCategory(String categoryId) =>
      const LocalExerciseRepository().getBuiltInExercisesByCategory(categoryId);

  @override
  Exercise? getBuiltInExerciseById(String exerciseId) =>
      const LocalExerciseRepository().getBuiltInExerciseById(exerciseId);

  @override
  Future<ExerciseRepositoryResult<Exercise?>> getExerciseById(
    String exerciseId,
  ) async {
    lookupCount++;
    if (fail) {
      return const ExerciseRepositoryFailure(
        ExerciseRepositoryFailureKind.unavailable,
      );
    }
    return ExerciseRepositorySuccess(
      exercise?.id == exerciseId ? exercise : null,
    );
  }

  @override
  Future<ExerciseRepositoryResult<List<Exercise>>> getCustomExercises() async =>
      const ExerciseRepositorySuccess([]);

  @override
  Future<ExerciseRepositoryResult<Exercise>> createCustomExercise(
    ExerciseDraft draft,
  ) async => const ExerciseRepositoryFailure(
    ExerciseRepositoryFailureKind.unavailable,
  );

  @override
  Future<ExerciseRepositoryResult<Exercise>> updateCustomExercise(
    Exercise exercise,
  ) async => const ExerciseRepositoryFailure(
    ExerciseRepositoryFailureKind.unavailable,
  );

  @override
  Future<ExerciseRepositoryResult<void>> deleteCustomExercise(
    String id,
  ) async => const ExerciseRepositoryFailure(
    ExerciseRepositoryFailureKind.unavailable,
  );
}

class _EditableExerciseRepository implements ExerciseRepository {
  _EditableExerciseRepository({required Exercise initial}) : current = initial;

  Exercise? current;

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
      const LocalExerciseRepository().getAllBuiltInExercises();

  @override
  List<Exercise> getBuiltInExercisesByCategory(String categoryId) =>
      const LocalExerciseRepository().getBuiltInExercisesByCategory(categoryId);

  @override
  Exercise? getBuiltInExerciseById(String exerciseId) =>
      const LocalExerciseRepository().getBuiltInExerciseById(exerciseId);

  @override
  Future<ExerciseRepositoryResult<Exercise?>> getExerciseById(
    String exerciseId,
  ) async {
    final value = current;
    return ExerciseRepositorySuccess(value?.id == exerciseId ? value : null);
  }

  @override
  Future<ExerciseRepositoryResult<List<Exercise>>> getCustomExercises() async =>
      ExerciseRepositorySuccess(current == null ? const [] : [current!]);

  @override
  Future<ExerciseRepositoryResult<Exercise>> createCustomExercise(
    ExerciseDraft draft,
  ) async => const ExerciseRepositoryFailure(
    ExerciseRepositoryFailureKind.unavailable,
  );

  @override
  Future<ExerciseRepositoryResult<Exercise>> updateCustomExercise(
    Exercise exercise,
  ) async {
    current = exercise;
    return ExerciseRepositorySuccess(exercise);
  }

  @override
  Future<ExerciseRepositoryResult<void>> deleteCustomExercise(String id) async {
    if (current?.id == id) current = null;
    return const ExerciseRepositorySuccess(null);
  }
}

const _ownerId = '123e4567-e89b-42d3-a456-426614174000';

Future<void> _pumpSettleSafe(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump();
}

Future<void> _pumpUntilRemoved(
  WidgetTester tester,
  Finder finder, {
  required String reason,
  int maxSteps = 20,
}) async {
  await tester.pump();
  for (var step = 0; step < maxSteps && finder.evaluate().isNotEmpty; step++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  await tester.pump();
  expect(finder, findsNothing, reason: reason);
}
