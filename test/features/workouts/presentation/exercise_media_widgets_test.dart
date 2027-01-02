import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/workouts/data/exercise_media_catalog.dart';
import 'package:fittrack/features/workouts/data/exercise_repository.dart';
import 'package:fittrack/features/workouts/domain/exercise.dart';
import 'package:fittrack/features/workouts/domain/exercise_category.dart';
import 'package:fittrack/features/workouts/domain/exercise_repository.dart';
import 'package:fittrack/features/workouts/presentation/exercise_details_page.dart';
import 'package:fittrack/features/workouts/presentation/exercise_illustration_view.dart';
import 'package:fittrack/features/workouts/presentation/exercise_repository_scope.dart';

void main() {
  const ownerA = '123e4567-e89b-42d3-a456-426614174000';
  const customExerciseId = '223e4567-e89b-42d3-a456-426614174051';

  group('ExerciseIllustrationView & fallback', () {
    testWidgets('renders offline start-to-end diagram and adapts on 320px / 2.0x text', (tester) async {
      final asset = ExerciseMediaCatalog.illustrationForExerciseId('barbell_bench_press')!;

      // Wide viewport -> two columns.
      tester.view.physicalSize = const Size(600, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: SingleChildScrollView(
              child: ExerciseIllustrationView(asset: asset),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(const Key('exercise_illustration_offline_badge')), findsOneWidget);
      expect(find.byKey(const Key('exercise_illustration_two_column')), findsOneWidget);
      expect(find.byKey(const Key('exercise_illustration_start_panel')), findsOneWidget);
      expect(find.byKey(const Key('exercise_illustration_end_panel')), findsOneWidget);
      expect(find.byKey(const Key('exercise_illustration_attribution')), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Narrow 320px + 2.0x text scale -> stacked layout, zero overflow.
      tester.view.physicalSize = const Size(320, 568);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
            child: Scaffold(
              body: SingleChildScrollView(
                child: ExerciseIllustrationView(asset: asset),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(const Key('exercise_illustration_stacked')), findsOneWidget);
      expect(find.byKey(const Key('exercise_illustration_offline_badge')), findsOneWidget);
      expect(find.text('Offline movement diagram'), findsOneWidget);
      expect(find.text('Start -> Finish'), findsOneWidget);
      expect(find.byKey(const Key('exercise_illustration_start_panel')), findsOneWidget);
      expect(find.byKey(const Key('exercise_illustration_end_panel')), findsOneWidget);
      expect(find.text(asset.startCaption), findsOneWidget);
      expect(find.text(asset.endCaption), findsOneWidget);
      expect(find.byKey(const Key('exercise_illustration_attribution')), findsOneWidget);
      expect(
        tester.getRect(find.byKey(const Key('exercise_illustration_offline_badge'))).right,
        lessThanOrEqualTo(320.01),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'wraps offline diagram badge inside card-constrained 320px viewport at 2.0x text scale in light and dark themes',
      (tester) async {
        final asset = ExerciseMediaCatalog.illustrationForExerciseId('barbell_curl')!;
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        for (final theme in [AppTheme.light, AppTheme.dark]) {
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: const TextScaler.linear(2.0),
                ),
                child: child!,
              ),
              home: Scaffold(
                body: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: ExerciseIllustrationView(asset: asset),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump();

          expect(find.byKey(const Key('exercise_illustration_stacked')), findsOneWidget);
          expect(find.text('Offline movement diagram'), findsOneWidget);
          expect(find.text(asset.startCaption), findsOneWidget);
          expect(find.text(asset.endCaption), findsOneWidget);
          final badgeRect = tester.getRect(
            find.byKey(const Key('exercise_illustration_offline_badge')),
          );
          expect(badgeRect.left, greaterThanOrEqualTo(0));
          expect(badgeRect.right, lessThanOrEqualTo(320.01));
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets('renders neutral fallback when illustration is absent', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(
            body: ExerciseIllustrationFallback(
              exerciseName: 'My Custom Press',
              isCustomExercise: true,
            ),
          ),
        ),
      );
      expect(find.byKey(const Key('exercise_illustration_fallback')), findsOneWidget);
      expect(find.text('No built-in diagram'), findsOneWidget);
      expect(
        find.text('Custom exercises rely on your written steps and muscle anatomy.'),
        findsOneWidget,
      );
    });
  });

  group('ExerciseDetailsPage illustration integration', () {
    testWidgets('built-in exercises display offline diagrams and no demonstration video section', (tester) async {
      for (final entry in [
        ('barbell_bench_press', 'Barbell Bench Press', AppTheme.dark),
        ('push_up', 'Push-Up', AppTheme.light),
      ]) {
        await tester.pumpWidget(
          ExerciseRepositoryScope(
            repository: const LocalExerciseRepository(),
            child: MaterialApp(
              theme: entry.$3,
              home: ExerciseDetailsPage(
                key: ValueKey(entry.$1),
                exerciseId: entry.$1,
              ),
            ),
          ),
        );
        await _pumpUntilFound(tester, find.text(entry.$2));

        expect(find.byKey(const Key('exercise_illustration_section')), findsOneWidget);
        expect(find.byKey(const Key('exercise_illustration_view')), findsOneWidget);
        expect(find.byKey(const Key('exercise_video_section')), findsNothing);
      }
    });

    testWidgets('custom exercise displays neutral fallback and no demonstration video section', (tester) async {
      final custom = Exercise(
        id: customExerciseId,
        name: 'My Custom Press',
        categoryId: 'chest',
        description: 'Custom unilateral press.',
        instructions: const ['Set up.', 'Press smoothly.'],
        primaryMuscles: const ['Chest'],
        difficulty: ExerciseDifficulty.intermediate,
        type: ExerciseType.strength,
        source: ExerciseSource.custom,
        ownerUserId: ownerA,
      );

      await tester.pumpWidget(
        ExerciseRepositoryScope(
          repository: _StaticCustomExerciseRepository(custom, ownerId: ownerA),
          child: MaterialApp(
            theme: AppTheme.light,
            home: ExerciseDetailsPage(exerciseId: custom.id),
          ),
        ),
      );
      await _pumpUntilFound(
        tester,
        find.byKey(const Key('exercise_illustration_fallback')),
      );

      expect(find.byKey(const Key('exercise_illustration_fallback')), findsOneWidget);
      expect(find.byKey(const Key('exercise_video_section')), findsNothing);
    });
  });
}

/// Pumps bounded frames until [target] appears without waiting indefinitely on
/// ExerciseDetailsPage's repeating ambient header animation.
Future<void> _pumpUntilFound(
  WidgetTester tester,
  Finder target, {
  int maxPumps = 20,
}) async {
  for (var i = 0; i < maxPumps; i++) {
    await tester.pump();
    if (target.evaluate().isNotEmpty) return;
  }
}

class _StaticCustomExerciseRepository implements ExerciseRepository {
  _StaticCustomExerciseRepository(this.exercise, {required this.ownerId});

  final Exercise exercise;
  final String ownerId;
  final _base = const LocalExerciseRepository();

  @override
  bool get canManageCustomExercises => true;

  @override
  bool canManageExercise(Exercise item) =>
      item.source == ExerciseSource.custom && item.ownerUserId == ownerId;

  @override
  List<ExerciseCategory> get categories => _base.categories;

  @override
  List<Exercise> getAllBuiltInExercises() => _base.getAllBuiltInExercises();

  @override
  List<Exercise> getBuiltInExercisesByCategory(String categoryId) =>
      _base.getBuiltInExercisesByCategory(categoryId);

  @override
  Exercise? getBuiltInExerciseById(String exerciseId) =>
      _base.getBuiltInExerciseById(exerciseId);

  @override
  Future<ExerciseRepositoryResult<Exercise?>> getExerciseById(
    String exerciseId,
  ) async => exerciseId == exercise.id
      ? ExerciseRepositorySuccess(exercise)
      : ExerciseRepositorySuccess(_base.getBuiltInExerciseById(exerciseId));

  @override
  Future<ExerciseRepositoryResult<List<Exercise>>> getCustomExercises() async =>
      ExerciseRepositorySuccess([exercise]);

  @override
  Future<ExerciseRepositoryResult<Exercise>> createCustomExercise(
    ExerciseDraft draft,
  ) async => const ExerciseRepositoryFailure(
    ExerciseRepositoryFailureKind.unavailable,
  );

  @override
  Future<ExerciseRepositoryResult<Exercise>> updateCustomExercise(
    Exercise updated,
  ) async => ExerciseRepositorySuccess(updated);

  @override
  Future<ExerciseRepositoryResult<void>> deleteCustomExercise(
    String exerciseId,
  ) async => const ExerciseRepositorySuccess(null);
}
