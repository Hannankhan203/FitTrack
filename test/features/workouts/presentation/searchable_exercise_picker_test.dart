import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/workouts/data/exercise_repository.dart';
import 'package:fittrack/features/workouts/domain/exercise.dart';
import 'package:fittrack/features/workouts/domain/exercise_repository.dart';
import 'package:fittrack/features/workouts/presentation/searchable_exercise_picker.dart';

const _ownerId = '123e4567-e89b-42d3-a456-426614174000';

final _customExercise = Exercise(
  id: '223e4567-e89b-42d3-a456-426614174555',
  name: 'Single-Arm Landmine Press',
  categoryId: 'shoulders',
  description: 'Unilateral pressing pattern for shoulder stability.',
  instructions: const [
    'Brace your core and stagger your stance.',
    'Press the sleeve up and slightly forward.',
  ],
  primaryMuscles: const ['Front Deltoids'],
  secondaryMuscles: const ['Triceps', 'Core'],
  primaryMuscleGroups: const [MuscleGroup.anteriorDeltoids],
  secondaryMuscleGroups: const [MuscleGroup.triceps, MuscleGroup.core],
  equipment: const [Equipment.barbell],
  difficulty: ExerciseDifficulty.intermediate,
  type: ExerciseType.strength,
  source: ExerciseSource.custom,
  ownerUserId: _ownerId,
  defaultRestSeconds: 75,
  safetyTips: const ['Avoid overarching the lower back at lockout.'],
  commonMistakes: const ['Twisting the torso to heave the bar upward.'],
);

class _StubExerciseRepository extends LocalExerciseRepository {
  _StubExerciseRepository({
    this.customExercises = const [],
    this.failCustom = false,
  });

  final List<Exercise> customExercises;
  bool failCustom;

  @override
  bool get canManageCustomExercises => true;

  @override
  bool canManageExercise(Exercise exercise) =>
      exercise.source == ExerciseSource.custom &&
      exercise.ownerUserId == _ownerId;

  @override
  Future<ExerciseRepositoryResult<List<Exercise>>> getCustomExercises() async {
    if (failCustom) {
      return const ExerciseRepositoryFailure(
        ExerciseRepositoryFailureKind.unavailable,
      );
    }
    return ExerciseRepositorySuccess(customExercises);
  }

  @override
  Future<ExerciseRepositoryResult<Exercise?>> getExerciseById(String id) async {
    for (final custom in customExercises) {
      if (custom.id == id) return ExerciseRepositorySuccess(custom);
    }
    return super.getExerciseById(id);
  }
}

Widget _hostApp({
  required ExerciseRepository repository,
  required ValueChanged<Exercise?> onPicked,
  bool excludeCardio = false,
  Set<String> selectedKeys = const {},
  double textScale = 1.0,
}) => FitTrackMotionScope(
  config: const FitTrackMotionConfig(reducedMotion: true),
  child: MaterialApp(
    theme: AppTheme.light,
    darkTheme: AppTheme.dark,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: TextScaler.linear(textScale),
      ),
      child: child!,
    ),
    home: Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: FilledButton(
            key: const Key('open_picker_btn'),
            onPressed: () async {
              final picked = await showSearchableExercisePicker(
                context: context,
                exerciseRepository: repository,
                selectedKeys: selectedKeys,
                excludeCardio: excludeCardio,
                keyPrefix: 'active',
                itemKeyPrefix: 'active_pick',
              );
              onPicked(picked);
            },
            child: const Text('Open picker'),
          ),
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets(
    'supports search and filters for source, category, type, difficulty, equipment, and muscle group',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      Exercise? selected;
      final repository = _StubExerciseRepository(
        customExercises: [_customExercise],
      );
      await tester.pumpWidget(
        _hostApp(repository: repository, onPicked: (e) => selected = e),
      );

      await tester.tap(find.byKey(const Key('open_picker_btn')));
      await tester.pumpAndSettle();

      // Search by name matches custom exercise.
      await tester.enterText(
        find.byKey(const Key('active_exercise_search')),
        'Landmine',
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(Key('active_pick_custom_${_customExercise.id}')),
        findsOneWidget,
      );
      expect(find.text('Custom'), findsWidgets);

      // Clear search and open advanced filters.
      await tester.tap(find.byKey(const Key('active_exercise_search_clear')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('active_picker_more_filters')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('active_picker_advanced_filters')),
        findsOneWidget,
      );

      // Filter by ExerciseType.bodyweight + Difficulty.beginner + MuscleGroup.core.
      // Type and difficulty rows wrap inside wide dialogs so both chips are
      // directly visible and tappable without hitting the modal barrier.
      await tester.tap(find.byKey(const Key('active_picker_type_bodyweight')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilterChip>(
              find.byKey(const Key('active_picker_type_bodyweight')),
            )
            .selected,
        isTrue,
      );
      await tester.tap(
        find.byKey(const Key('active_picker_difficulty_beginner')),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilterChip>(
              find.byKey(const Key('active_picker_difficulty_beginner')),
            )
            .selected,
        isTrue,
      );

      await _scrollPickerTo(
        tester,
        find.byKey(const Key('active_picker_muscle_core')),
      );
      await tester.tap(find.byKey(const Key('active_picker_muscle_core')));
      await tester.pumpAndSettle();

      // Front Plank matches bodyweight + beginner + core.
      expect(
        find.byKey(const Key('active_pick_builtIn_front_plank')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('active_pick_builtIn_barbell_bench_press')),
        findsNothing,
      );

      // Filter by equipment barbell produces empty state under bodyweight+core,
      // and Clear filters restores the full list.
      await _scrollPickerTo(
        tester,
        find.byKey(const Key('active_picker_equipment_barbell')),
      );
      await tester.tap(
        find.byKey(const Key('active_picker_equipment_barbell')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('active_picker_empty_state')),
        findsOneWidget,
      );

      await _scrollPickerTo(
        tester,
        find.byKey(const Key('active_picker_clear_filters')),
      );
      await tester.tap(find.byKey(const Key('active_picker_clear_filters')));
      await tester.pumpAndSettle();
      await _scrollPickerTo(
        tester,
        find.byKey(const Key('active_pick_builtIn_barbell_bench_press')),
      );
      await tester.tap(
        find.byKey(const Key('active_pick_builtIn_barbell_bench_press')),
      );
      await tester.pumpAndSettle();

      expect(selected?.id, 'barbell_bench_press');
      expect(
        find.byKey(const Key('active_exercise_picker_dialog')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'combines exercise type and difficulty filters cleanly and dismisses without leaving a modal barrier',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      Exercise? selected = _customExercise;
      final repository = _StubExerciseRepository(
        customExercises: [_customExercise],
      );
      await tester.pumpWidget(
        _hostApp(repository: repository, onPicked: (e) => selected = e),
      );

      await tester.tap(find.byKey(const Key('open_picker_btn')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('active_exercise_picker_dialog')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('active_picker_more_filters')));
      await tester.pumpAndSettle();

      // Selecting ExerciseType.bodyweight narrows to bodyweight exercises.
      await tester.tap(find.byKey(const Key('active_picker_type_bodyweight')));
      await tester.pumpAndSettle();
      await _scrollPickerTo(
        tester,
        find.byKey(const Key('active_pick_builtIn_push_up')),
      );
      expect(
        find.byKey(const Key('active_pick_builtIn_push_up')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('active_pick_builtIn_bench_dip')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('active_pick_builtIn_barbell_bench_press')),
        findsNothing,
      );

      // Adding ExerciseDifficulty.beginner removes intermediate bodyweight moves.
      await _scrollPickerTo(
        tester,
        find.byKey(const Key('active_picker_difficulty_beginner')),
      );
      await tester.tap(
        find.byKey(const Key('active_picker_difficulty_beginner')),
      );
      await tester.pumpAndSettle();
      await _scrollPickerTo(
        tester,
        find.byKey(const Key('active_pick_builtIn_push_up')),
      );
      expect(
        find.byKey(const Key('active_pick_builtIn_push_up')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('active_pick_builtIn_bench_dip')),
        findsNothing,
      );

      // Dismissing via Cancel closes cleanly and leaves no barrier blocking the trigger.
      await tester.tap(find.byKey(const Key('active_picker_cancel')));
      await tester.pumpAndSettle();
      expect(selected, isNull);
      expect(
        find.byKey(const Key('active_exercise_picker_dialog')),
        findsNothing,
      );

      // Re-opening proves the underlying page is interactive with no lingering barrier.
      await tester.tap(find.byKey(const Key('open_picker_btn')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('active_exercise_picker_dialog')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('active_picker_close')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('active_exercise_picker_dialog')),
        findsNothing,
      );

      // Verify compact bottom-sheet mode also selects type + difficulty and dismisses cleanly.
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('open_picker_btn')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('active_exercise_picker_sheet')),
        findsOneWidget,
      );

      await _scrollPickerTo(
        tester,
        find.byKey(const Key('active_picker_more_filters')),
      );
      await tester.tap(find.byKey(const Key('active_picker_more_filters')));
      await tester.pumpAndSettle();
      await _scrollPickerTo(
        tester,
        find.byKey(const Key('active_picker_type_bodyweight')),
      );
      await tester.tap(find.byKey(const Key('active_picker_type_bodyweight')));
      await tester.pumpAndSettle();
      await _scrollPickerTo(
        tester,
        find.byKey(const Key('active_picker_difficulty_beginner')),
      );
      await tester.tap(
        find.byKey(const Key('active_picker_difficulty_beginner')),
      );
      await tester.pumpAndSettle();
      await _scrollPickerTo(
        tester,
        find.byKey(const Key('active_pick_builtIn_push_up')),
      );
      expect(
        find.byKey(const Key('active_pick_builtIn_push_up')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('active_pick_builtIn_bench_dip')),
        findsNothing,
      );

      await tester.tap(find.byKey(const Key('active_picker_close')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('active_exercise_picker_sheet')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'opens ExerciseDetailsPage with instructions, safety tips, and common mistakes before choosing',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      Exercise? selected;
      final repository = _StubExerciseRepository(
        customExercises: [_customExercise],
      );
      await tester.pumpWidget(
        _hostApp(repository: repository, onPicked: (e) => selected = e),
      );

      await tester.tap(find.byKey(const Key('open_picker_btn')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('active_exercise_search')),
        'Landmine',
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(Key('active_pick_details_custom_${_customExercise.id}')),
      );
      await tester.pumpAndSettle();

      // Verify ExerciseDetailsPage rendered full guidance without selecting yet.
      expect(find.text('Exercise details'), findsOneWidget);
      expect(find.text(_customExercise.name), findsOneWidget);
      expect(
        find.byKey(const Key('exercise_safety_tips_section')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('exercise_common_mistakes_section')),
        findsOneWidget,
      );
      expect(
        find.text('Avoid overarching the lower back at lockout.'),
        findsOneWidget,
      );
      expect(selected, isNull);

      // Navigate back to the picker and select the exercise.
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(Key('active_pick_custom_${_customExercise.id}')),
      );
      await tester.pumpAndSettle();
      expect(selected?.id, _customExercise.id);
    },
  );

  testWidgets(
    'handles custom-exercise load failure gracefully with built-in fallback and retry',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repository = _StubExerciseRepository(
        customExercises: [_customExercise],
        failCustom: true,
      );
      await tester.pumpWidget(
        _hostApp(repository: repository, onPicked: (_) {}),
      );

      await tester.tap(find.byKey(const Key('open_picker_btn')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('active_picker_custom_error')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('active_pick_builtIn_barbell_bench_press')),
        findsOneWidget,
      );

      repository.failCustom = false;
      await tester.tap(find.byKey(const Key('active_picker_retry_custom')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('active_picker_custom_error')), findsNothing);
      await tester.tap(find.byKey(const Key('active_picker_source_custom')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(Key('active_pick_custom_${_customExercise.id}')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'renders cleanly as a bottom sheet on narrow 320px screen at 2.0x text scale',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repository = _StubExerciseRepository(
        customExercises: [_customExercise],
      );
      await tester.pumpWidget(
        _hostApp(
          repository: repository,
          onPicked: (_) {},
          selectedKeys: {'builtIn:barbell_bench_press'},
          textScale: 2.0,
        ),
      );

      await tester.tap(find.byKey(const Key('open_picker_btn')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('active_exercise_picker_sheet')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}

Future<void> _scrollPickerTo(WidgetTester tester, Finder target) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();

  final scrollView = find.byKey(const Key('active_exercise_picker_scroll'));
  if (target.evaluate().isEmpty) {
    final pickerScrollable = find.descendant(
      of: scrollView,
      matching: find.byElementPredicate((element) {
        final widget = element.widget;
        if (widget is! Scrollable ||
            widget.axisDirection != AxisDirection.down) {
          return false;
        }
        var isNested = false;
        element.visitAncestorElements((ancestor) {
          if (ancestor.widget.key ==
              const Key('active_exercise_picker_scroll')) {
            return false;
          }
          if (ancestor.widget is Scrollable ||
              ancestor.widget is EditableText) {
            isNested = true;
            return false;
          }
          return true;
        });
        return !isNested;
      }),
    );
    await tester.scrollUntilVisible(target, 180, scrollable: pickerScrollable);
  }
  await Scrollable.ensureVisible(tester.element(target), alignment: 0.5);
  await tester.pumpAndSettle();

  final viewportRect = tester.getRect(scrollView);
  final targetRect = tester.getRect(target);
  expect(targetRect.left, greaterThanOrEqualTo(viewportRect.left - 0.01));
  expect(targetRect.right, lessThanOrEqualTo(viewportRect.right + 0.01));
  expect(targetRect.top, greaterThanOrEqualTo(viewportRect.top - 0.01));
  expect(targetRect.bottom, lessThanOrEqualTo(viewportRect.bottom + 0.01));
}

