import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/workouts/data/exercise_catalog.dart';
import 'package:fittrack/features/workouts/domain/exercise.dart';
import 'package:fittrack/features/workouts/presentation/muscle_anatomy_map.dart';
import 'package:fittrack/features/workouts/presentation/muscle_anatomy_mapping.dart';

void main() {
  group('ResolvedExerciseAnatomy & mapping', () {
    test('maps every one of the 30 canonical MuscleGroup values to at least one region', () {
      expect(MuscleGroup.values.length, 30);
      for (final muscle in MuscleGroup.values) {
        final regions = anatomyRegionsForMuscle(muscle);
        expect(
          regions,
          isNotEmpty,
          reason: 'Expected at least one anatomical region for ${muscle.id}',
        );
      }
    });

    test('every AnatomyRegionId tap center hit-tests back to its own region', () {
      for (final region in AnatomyRegionId.values) {
        final center = anatomyRegionTapCenter(region);
        final hit = hitTestAnatomyRegion(region.view, center);
        expect(
          hit,
          region,
          reason:
              'Expected center $center to hit $region on ${region.view.name}, got $hit',
        );
      }
    });

    test(
      'primary role takes precedence over secondary role on shared regions',
      () {
        final resolved = ResolvedExerciseAnatomy.fromMuscleGroups(
          primaryMuscles: const [MuscleGroup.upperTrapezius],
          secondaryMuscles: const [MuscleGroup.trapezius],
        );
        expect(
          resolved.regionRoles[AnatomyRegionId.upperTrapezius],
          MuscleRole.primary,
        );
        expect(
          resolved.regionRoles[AnatomyRegionId.upperBack],
          MuscleRole.secondary,
        );
        final inspection = resolved.inspectRegion(
          AnatomyRegionId.upperTrapezius,
        );
        expect(inspection.muscle, MuscleGroup.upperTrapezius);
        expect(inspection.role, MuscleRole.primary);
      },
    );

    test('defaults to front view for front-primary exercises and back view for back-primary exercises', () {
      final benchPress = ExerciseCatalog.builtInExercises.firstWhere(
        (e) => e.id == 'barbell_bench_press',
      );
      final latPulldown = ExerciseCatalog.builtInExercises.firstWhere(
        (e) => e.id == 'lat_pulldown',
      );

      final benchAnatomy = ResolvedExerciseAnatomy.fromExercise(benchPress);
      expect(benchAnatomy.defaultView, AnatomyViewSide.front);
      expect(benchAnatomy.hasFrontHighlights, isTrue);
      expect(benchAnatomy.hasBackHighlights, isTrue);
      expect(benchAnatomy.hasHighlightsOnBothViews, isTrue);

      final pulldownAnatomy = ResolvedExerciseAnatomy.fromExercise(latPulldown);
      expect(pulldownAnatomy.defaultView, AnatomyViewSide.back);
      expect(pulldownAnatomy.hasBackHighlights, isTrue);
      expect(pulldownAnatomy.hasFrontHighlights, isTrue);
    });

    test('highlights both front and back views for bilateral/both-view canonical muscles', () {
      for (final bothMuscle in const [
        MuscleGroup.lateralDeltoids,
        MuscleGroup.brachioradialis,
        MuscleGroup.forearms,
        MuscleGroup.footStabilizers,
      ]) {
        final resolved = ResolvedExerciseAnatomy.fromMuscleGroups(
          primaryMuscles: [bothMuscle],
        );
        expect(
          resolved.hasFrontHighlights,
          isTrue,
          reason: '${bothMuscle.id} should highlight front view',
        );
        expect(
          resolved.hasBackHighlights,
          isTrue,
          reason: '${bothMuscle.id} should highlight back view',
        );
      }
    });

    test('surfaces deep/supporting muscles honestly without hiding them', () {
      final resolved = ResolvedExerciseAnatomy.fromMuscleGroups(
        primaryMuscles: const [MuscleGroup.posteriorDeltoids],
        secondaryMuscles: const [MuscleGroup.rotatorCuff],
      );
      expect(resolved.deepMusclesInvolved, contains(MuscleGroup.rotatorCuff));
      final inspection = resolved.inspectRegion(AnatomyRegionId.rotatorCuff);
      expect(inspection.muscle, MuscleGroup.rotatorCuff);
      expect(inspection.role, MuscleRole.secondary);
      expect(inspection.isDeepOrSupporting, isTrue);
    });

    test(
      'resolves legacy free-text exercises and preserves unknown labels safely',
      () {
        final legacy = Exercise(
          id: '223e4567-e89b-42d3-a456-426614174901',
          name: 'Legacy Press',
          categoryId: 'chest',
          description: 'Legacy custom exercise without canonical lists.',
          instructions: const [
            'Set your grip and brace your core.',
            'Press evenly to lockout.',
          ],
          primaryMuscles: const ['Chest', 'Serratus Anterior'],
          secondaryMuscles: const ['Mystery Stabilizer'],
          difficulty: ExerciseDifficulty.intermediate,
          type: ExerciseType.strength,
          source: ExerciseSource.custom,
          ownerUserId: '123e4567-e89b-42d3-a456-426614174000',
        );

        final resolved = ResolvedExerciseAnatomy.fromExercise(legacy);
        expect(resolved.primaryMuscles, contains(MuscleGroup.chest));
        expect(
          resolved.unmappedLabels,
          containsAll(['Serratus Anterior', 'Mystery Stabilizer']),
        );
        expect(resolved.hasAnyMappedMuscles, isTrue);
      },
    );
  });

  group('MuscleAnatomyMap widget', () {
    Widget wrapWidget(
      Widget child, {
      ThemeData? theme,
      double textScale = 1.0,
    }) => MaterialApp(
      theme: theme ?? AppTheme.light,
      builder: (context, inner) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: inner!,
      ),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: child,
        ),
      ),
    );

    testWidgets(
      'displays primary/secondary legend, switches front and back views, and identifies tapped muscle regions',
      (tester) async {
        final benchPress = ExerciseCatalog.builtInExercises.firstWhere(
          (e) => e.id == 'barbell_bench_press',
        );
        AnatomyRegionInspection? lastSelected;

        await tester.pumpWidget(
          wrapWidget(
            MuscleAnatomyMap.forExercise(
              exercise: benchPress,
              onRegionSelected: (inspection) => lastSelected = inspection,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('muscle_anatomy_map')), findsOneWidget);
        expect(find.byKey(const Key('anatomy_legend')), findsOneWidget);
        expect(find.text('Primary'), findsOneWidget);
        expect(find.text('Secondary'), findsOneWidget);
        expect(find.byKey(const Key('anatomy_painter_front')), findsOneWidget);
        expect(
          find.byKey(const Key('anatomy_inspection_hint')),
          findsOneWidget,
        );

        // Tap the chest region on the front canvas.
        final tapTarget = find.byKey(const Key('anatomy_canvas_tap_target'));
        final rect = tester.getRect(tapTarget);
        final chestCenter = anatomyRegionTapCenter(AnatomyRegionId.chest);
        final chestGlobal = Offset(
          rect.left + chestCenter.dx * (rect.width / anatomyCanvasSize.width),
          rect.top + chestCenter.dy * (rect.height / anatomyCanvasSize.height),
        );
        await tester.tapAt(chestGlobal);
        await tester.pumpAndSettle();

        expect(lastSelected?.muscle, MuscleGroup.chest);
        expect(lastSelected?.role, MuscleRole.primary);
        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('anatomy_selected_muscle_name')),
              )
              .data,
          'Chest',
        );
        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('anatomy_selected_muscle_role')),
              )
              .data,
          'Primary muscle',
        );

        // Switch to Back view using opposite-view hint button.
        expect(
          find.byKey(const Key('anatomy_switch_opposite_hint')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('anatomy_switch_opposite_hint')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('anatomy_painter_back')), findsOneWidget);
        expect(
          find.byKey(const Key('anatomy_inspection_hint')),
          findsOneWidget,
        );

        // Tap triceps on the back view -> identified as Secondary muscle.
        final backRect = tester.getRect(tapTarget);
        final tricepsCenter = anatomyRegionTapCenter(AnatomyRegionId.triceps);
        final tricepsGlobal = Offset(
          backRect.left +
              tricepsCenter.dx * (backRect.width / anatomyCanvasSize.width),
          backRect.top +
              tricepsCenter.dy * (backRect.height / anatomyCanvasSize.height),
        );
        await tester.tapAt(tricepsGlobal);
        await tester.pumpAndSettle();

        expect(lastSelected?.muscle, MuscleGroup.triceps);
        expect(lastSelected?.role, MuscleRole.secondary);
        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('anatomy_selected_muscle_name')),
              )
              .data,
          'Triceps',
        );
        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('anatomy_selected_muscle_role')),
              )
              .data,
          'Secondary muscle',
        );

        // Clear selected muscle after scrolling the callout into the viewport.
        final clearButton = find.byKey(const Key('anatomy_clear_selection'));
        await _scrollToWidget(tester, clearButton);
        await tester.tap(clearButton);
        await tester.pumpAndSettle();

        expect(lastSelected, isNull);
        expect(
          find.byKey(const Key('anatomy_selection_callout')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('anatomy_selected_muscle_name')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('anatomy_selected_muscle_role')),
          findsNothing,
        );
        expect(clearButton, findsNothing);
        expect(
          find.byKey(const Key('anatomy_inspection_hint')),
          findsOneWidget,
        );

        // Unselected anatomy map remains interactive on subsequent taps.
        await _tapAnatomyRegion(tester, AnatomyRegionId.lats);
        expect(lastSelected?.muscle, MuscleGroup.lats);
        expect(lastSelected?.role, isNull);
        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('anatomy_selected_muscle_name')),
              )
              .data,
          'Lats',
        );
        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('anatomy_selected_muscle_role')),
              )
              .data,
          'Not targeted',
        );
      },
    );

    testWidgets(
      'clear selection is reachable by scrolling on compact viewports, clears inspection state, and keeps anatomy map interactive',
      (tester) async {
        final benchPress = ExerciseCatalog.builtInExercises.firstWhere(
          (e) => e.id == 'barbell_bench_press',
        );

        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        for (final viewport in const [Size(800, 600), Size(390, 600)]) {
          tester.view.physicalSize = viewport;
          tester.view.devicePixelRatio = 1.0;

          AnatomyRegionInspection? lastSelected;
          await tester.pumpWidget(
            wrapWidget(
              MuscleAnatomyMap.forExercise(
                key: ValueKey('anatomy_${viewport.width}x${viewport.height}'),
                exercise: benchPress,
                onRegionSelected: (inspection) => lastSelected = inspection,
              ),
            ),
          );
          await tester.pumpAndSettle();

          // Select Chest on Front view and verify inspection details appear.
          await _tapAnatomyRegion(tester, AnatomyRegionId.chest);
          expect(lastSelected?.muscle, MuscleGroup.chest);
          expect(lastSelected?.role, MuscleRole.primary);
          expect(
            find.byKey(const Key('anatomy_selection_callout')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('anatomy_inspection_hint')),
            findsNothing,
          );

          // Scroll clear-selection button into view and clear the selection.
          final clearButton = find.byKey(const Key('anatomy_clear_selection'));
          await _scrollToWidget(tester, clearButton);
          await tester.tap(clearButton);
          await tester.pumpAndSettle();

          expect(lastSelected, isNull);
          expect(
            find.byKey(const Key('anatomy_selection_callout')),
            findsNothing,
          );
          expect(clearButton, findsNothing);
          expect(
            find.byKey(const Key('anatomy_inspection_hint')),
            findsOneWidget,
          );

          // Verify unselected map remains interactive on Front view.
          await _tapAnatomyRegion(tester, AnatomyRegionId.anteriorDeltoids);
          expect(lastSelected?.muscle, MuscleGroup.anteriorDeltoids);
          expect(lastSelected?.role, MuscleRole.secondary);
          expect(
            tester
                .widget<Text>(
                  find.byKey(const Key('anatomy_selected_muscle_name')),
                )
                .data,
            'Front Deltoids',
          );

          // Switching to Back view resets selection cleanly and allows selecting & clearing there too.
          final backToggle = find.byKey(const Key('anatomy_view_back'));
          await _scrollToWidget(tester, backToggle);
          await tester.tap(backToggle);
          await tester.pumpAndSettle();
          expect(lastSelected, isNull);
          expect(find.byKey(const Key('anatomy_painter_back')), findsOneWidget);
          expect(
            find.byKey(const Key('anatomy_inspection_hint')),
            findsOneWidget,
          );

          await _tapAnatomyRegion(tester, AnatomyRegionId.triceps);
          expect(lastSelected?.muscle, MuscleGroup.triceps);
          expect(lastSelected?.role, MuscleRole.secondary);

          await _scrollToWidget(tester, clearButton);
          await tester.tap(clearButton);
          await tester.pumpAndSettle();
          expect(lastSelected, isNull);
          expect(
            find.byKey(const Key('anatomy_selection_callout')),
            findsNothing,
          );
          expect(
            find.byKey(const Key('anatomy_inspection_hint')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'surfaces deep-muscle and unmapped legacy muscle disclosures honestly',
      (tester) async {
        final legacyWithDeep = ResolvedExerciseAnatomy.fromMuscleGroups(
          primaryMuscles: const [MuscleGroup.posteriorDeltoids],
          secondaryMuscles: const [MuscleGroup.rotatorCuff],
          unmappedLabels: const ['Serratus Anterior'],
        );

        await tester.pumpWidget(
          wrapWidget(MuscleAnatomyMap(anatomy: legacyWithDeep)),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('anatomy_deep_muscle_note')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('anatomy_unmapped_muscles_note')),
          findsOneWidget,
        );
        expect(find.textContaining('Serratus Anterior'), findsOneWidget);
      },
    );

    testWidgets(
      'renders cleanly at 320px width and 2.0x text scale in light and dark themes',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final benchPress = ExerciseCatalog.builtInExercises.firstWhere(
          (e) => e.id == 'barbell_bench_press',
        );

        for (final theme in [AppTheme.light, AppTheme.dark]) {
          await tester.pumpWidget(
            wrapWidget(
              MuscleAnatomyMap.forExercise(exercise: benchPress),
              theme: theme,
              textScale: 2.0,
            ),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          expect(find.byKey(const Key('muscle_anatomy_map')), findsOneWidget);
        }
      },
    );

    testWidgets(
      'uses compact view toggle labels at 390px card width with 2.0x text scale without overflow while preserving full labels at 1.0x',
      (tester) async {
        tester.view.physicalSize = const Size(390, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final benchPress = ExerciseCatalog.builtInExercises.firstWhere(
          (e) => e.id == 'barbell_bench_press',
        );

        // Matches ExerciseDetailsPage card inner width at 390px: 390 - 48 - 32 = 310px.
        Widget buildInDetailsCard({
          required ThemeData theme,
          required double textScale,
        }) => MaterialApp(
          theme: theme,
          builder: (context, inner) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: inner!,
          ),
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: MuscleAnatomyMap.forExercise(exercise: benchPress),
                ),
              ),
            ),
          ),
        );

        // Normal 1.0x scale keeps full "Front view" / "Back view" labels.
        await tester.pumpWidget(
          buildInDetailsCard(theme: AppTheme.light, textScale: 1.0),
        );
        await tester.pumpAndSettle();
        expect(find.text('Front view'), findsOneWidget);
        expect(find.text('Back view'), findsOneWidget);
        expect(find.text('Primary'), findsOneWidget);
        expect(find.text('Secondary'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Enlarged 2.0x scale switches to compact labels and fits within 310px inner card bounds.
        for (final theme in [AppTheme.light, AppTheme.dark]) {
          await tester.pumpWidget(
            buildInDetailsCard(theme: theme, textScale: 2.0),
          );
          await tester.pumpAndSettle();

          expect(find.text('Front'), findsOneWidget);
          expect(find.text('Back'), findsOneWidget);
          expect(find.text('Primary'), findsOneWidget);
          expect(find.text('Secondary'), findsOneWidget);
          expect(
            tester.getRect(find.byKey(const Key('anatomy_view_front'))).right,
            lessThanOrEqualTo(350.01),
          );
          expect(
            tester.getRect(find.byKey(const Key('anatomy_view_back'))).right,
            lessThanOrEqualTo(350.01),
          );
          expect(
            tester.getRect(find.byKey(const Key('anatomy_legend'))).right,
            lessThanOrEqualTo(350.01),
          );
          expect(tester.takeException(), isNull);
        }
      },
    );
  });
}

Future<void> _scrollToWidget(WidgetTester tester, Finder target) async {
  await Scrollable.ensureVisible(tester.element(target), alignment: 0.5);
  await tester.pumpAndSettle();
  final scrollView = find.byType(SingleChildScrollView);
  final viewportRect = tester.getRect(scrollView);
  final targetRect = tester.getRect(target);
  expect(targetRect.top, greaterThanOrEqualTo(viewportRect.top - 0.01));
  expect(targetRect.bottom, lessThanOrEqualTo(viewportRect.bottom + 0.01));
}

Future<void> _tapAnatomyRegion(
  WidgetTester tester,
  AnatomyRegionId region,
) async {
  final tapTarget = find.byKey(const Key('anatomy_canvas_tap_target'));
  await _scrollToWidget(tester, tapTarget);
  final rect = tester.getRect(tapTarget);
  final normalized = anatomyRegionTapCenter(region);
  final globalPoint = Offset(
    rect.left + normalized.dx * (rect.width / anatomyCanvasSize.width),
    rect.top + normalized.dy * (rect.height / anatomyCanvasSize.height),
  );
  await tester.tapAt(globalPoint);
  await tester.pumpAndSettle();
}
