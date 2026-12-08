import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/workouts/data/exercise_repository.dart';
import 'package:fittrack/features/workouts/domain/exercise.dart';
import 'package:fittrack/features/workouts/presentation/exercise_repository_scope.dart';
import 'package:fittrack/features/workouts/presentation/workouts_page.dart';

void main() {
  testWidgets('shows the complete offline catalog and all categories', (
    tester,
  ) async {
    await _open(tester);

    expect(find.text('Exercise Library'), findsOneWidget);
    expect(find.text('54 exercises available offline'), findsOneWidget);
    expect(find.text('54 exercises'), findsOneWidget);
    expect(find.text('Barbell Bench Press'), findsOneWidget);
    for (final category in const [
      'all',
      'chest',
      'back',
      'shoulders',
      'biceps',
      'triceps',
      'forearms',
      'legs',
      'glutes',
      'calves',
      'core',
      'cardio',
      'full_body',
    ]) {
      expect(find.byKey(Key('exercise_category_$category')), findsOneWidget);
    }
  });

  testWidgets(
    'searches exercise names case-insensitively and trims whitespace',
    (tester) async {
      await _open(tester);
      await tester.enterText(
        find.byKey(const Key('exercise_search_field')),
        '  bArBeLl cUrL  ',
      );
      await tester.pumpAndSettle();

      expect(find.text('1 exercise'), findsOneWidget);
      expect(
        find.byKey(const Key('exercise_name_barbell_curl')),
        findsOneWidget,
      );
      expect(find.text('Barbell Bench Press'), findsNothing);
    },
  );

  testWidgets('searches primary muscles and equipment', (tester) async {
    await _open(tester);
    await tester.enterText(
      find.byKey(const Key('exercise_search_field')),
      'Brachialis',
    );
    await tester.pumpAndSettle();
    expect(find.text('Hammer Curl'), findsOneWidget);
    expect(find.text('1 exercise'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('exercise_search_field')),
      'Lats',
    );
    await tester.pumpAndSettle();
    expect(find.text('Lat Pulldown'), findsOneWidget);
    expect(find.textContaining('exercises'), findsWidgets);

    await tester.enterText(
      find.byKey(const Key('exercise_search_field')),
      'hip-hinged row',
    );
    await tester.pumpAndSettle();
    expect(find.text('Barbell Bent-Over Row'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('exercise_search_field')),
      'Cable Machine',
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('exercise_library_result_count')),
      findsOneWidget,
    );
    expect(find.text('1 exercise'), findsNothing);
    expect(find.textContaining('exercises'), findsWidgets);
    expect(find.text('Lat Pulldown'), findsOneWidget);
  });

  testWidgets('category filters update results and selected chip state', (
    tester,
  ) async {
    await _open(tester);
    final legsChip = tester.widget<FilterChip>(
      find.byKey(const Key('exercise_category_legs')),
    );
    expect(legsChip.selected, isFalse);
    await tester.ensureVisible(find.byKey(const Key('exercise_category_legs')));
    await tester.tap(find.byKey(const Key('exercise_category_legs')));
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<FilterChip>(find.byKey(const Key('exercise_category_legs')))
          .selected,
      isTrue,
    );
    expect(find.text('5 exercises'), findsOneWidget);
    expect(find.text('Leg Press'), findsOneWidget);
    expect(find.text('Barbell Curl'), findsNothing);
    await tester.ensureVisible(find.byKey(const Key('exercise_category_all')));
    await tester.tap(find.byKey(const Key('exercise_category_all')));
    await tester.pumpAndSettle();
    expect(find.text('54 exercises'), findsOneWidget);
  });

  testWidgets('search and category filters combine without clearing query', (
    tester,
  ) async {
    await _open(tester);
    final search = find.byKey(const Key('exercise_search_field'));
    await tester.enterText(search, 'curl');
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const Key('exercise_category_biceps')),
    );
    await tester.tap(find.byKey(const Key('exercise_category_biceps')));
    await tester.pumpAndSettle();

    expect(tester.widget<TextField>(search).controller!.text, 'curl');
    expect(find.text('5 exercises'), findsOneWidget);
    expect(find.text('Barbell Curl'), findsOneWidget);
    expect(find.text('Cable Chest Fly'), findsNothing);
  });

  testWidgets('clear search and empty-result state offer useful recovery', (
    tester,
  ) async {
    await _open(tester);
    final search = find.byKey(const Key('exercise_search_field'));
    await tester.enterText(search, 'not an exercise');
    await tester.pumpAndSettle();
    expect(find.textContaining('No exercises match'), findsOneWidget);
    expect(find.byKey(const Key('exercise_search_clear')), findsOneWidget);
    await tester.tap(find.byKey(const Key('exercise_search_clear')));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(search).controller!.text, isEmpty);
    expect(find.text('54 exercises'), findsOneWidget);
  });

  testWidgets('exercise card exposes a selection callback', (tester) async {
    Exercise? selected;
    await _open(tester, onExerciseSelected: (exercise) => selected = exercise);
    await tester.tap(
      find.byKey(const Key('exercise_item_barbell_bench_press')),
    );
    expect(selected?.name, 'Barbell Bench Press');
  });

  testWidgets('library fits a narrow viewport and follows the dark theme', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await _open(tester, themeMode: ThemeMode.dark);
    expect(find.text('Exercise Library'), findsOneWidget);
    expect(tester.takeException(), isNull);
    expect(
      Theme.of(tester.element(find.text('Exercise Library'))).brightness,
      Brightness.dark,
    );
  });
}

Future<void> _open(
  WidgetTester tester, {
  ValueChanged<Exercise>? onExerciseSelected,
  ThemeMode themeMode = ThemeMode.light,
}) async {
  await tester.pumpWidget(
    ExerciseRepositoryScope(
      repository: const LocalExerciseRepository(),
      child: MaterialApp(
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        themeMode: themeMode,
        home: Scaffold(
          body: WorkoutsPage(onExerciseSelected: onExerciseSelected),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}
