import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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
      expect(find.text('Biceps'), findsWidgets);
      expect(find.text('Primary muscles'), findsOneWidget);
      expect(find.text('Secondary muscles'), findsOneWidget);
      expect(find.text('Biceps'), findsWidgets);
      expect(find.text('Forearms'), findsOneWidget);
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
    await tester.pumpAndSettle();
    final bicepsChip = find.byKey(const Key('exercise_category_biceps'));
    await tester.ensureVisible(bicepsChip);
    await tester.tap(bicepsChip);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('exercise_item_barbell_curl')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('exercise_details_name')), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(search).controller!.text, 'curl');
    expect(tester.widget<FilterChip>(bicepsChip).selected, isTrue);
    expect(find.byKey(const Key('exercise_name_barbell_curl')), findsOneWidget);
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
        List.filled(160, 'Detailed movement instruction').join(' '),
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
      await tester.pumpAndSettle();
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
    await tester.pumpAndSettle();
    expect(fake.lookupCount, 2);
  });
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
  await tester.pumpAndSettle();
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
              onExerciseSelected: (exercise) async {
                await Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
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
  await tester.pumpAndSettle();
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

const _ownerId = '123e4567-e89b-42d3-a456-426614174000';
