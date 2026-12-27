import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/core/constants/app_spacing.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/nutrition/data/built_in_food_catalog.dart';
import 'package:fittrack/features/nutrition/domain/custom_food_repository.dart';
import 'package:fittrack/features/nutrition/domain/food_item.dart';
import 'package:fittrack/features/nutrition/domain/food_category.dart';
import 'package:fittrack/features/nutrition/domain/food_nutrition.dart';
import 'package:fittrack/features/nutrition/domain/food_page.dart';
import 'package:fittrack/features/nutrition/domain/food_provenance.dart';
import 'package:fittrack/features/nutrition/domain/food_repository.dart';
import 'package:fittrack/features/nutrition/domain/food_serving.dart';
import 'package:fittrack/features/nutrition/domain/food_source_view.dart';
import 'package:fittrack/features/nutrition/presentation/food_detail_page.dart';
import 'package:fittrack/features/nutrition/presentation/custom_food_form_page.dart';
import 'package:fittrack/features/nutrition/presentation/nutrition_page.dart';
import 'package:fittrack/shared/widgets/app_loading_indicator.dart';
import 'package:fittrack/shared/widgets/section_header.dart';

void main() {
  testWidgets('failed lifecycle refresh keeps the last food results visible', (
    tester,
  ) async {
    final repository = _RefreshableFoodRepository();
    final refreshVersion = ValueNotifier(0);
    addTearDown(refreshVersion.dispose);
    await tester.pumpWidget(
      ValueListenableBuilder<int>(
        valueListenable: refreshVersion,
        builder: (context, version, _) => _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: NutritionPage(
              repository: repository,
              refreshVersion: version,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Foods'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'banana');
    await tester.pumpAndSettle();
    expect(find.text('Banana'), findsOneWidget);

    repository.failBrowse = true;
    refreshVersion.value++;
    await tester.pumpAndSettle();

    expect(find.text('Banana'), findsOneWidget);
    expect(find.text('Could not refresh foods'), findsOneWidget);
    expect(find.textContaining('previously loaded list'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'source-filtered search, details and serving calculation work offline',
    (tester) async {
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: NutritionPage(repository: const BuiltInFoodRepository()),
          ),
        ),
      );
      await _pumpSettleSafe(tester);
      await tester.tap(find.byKey(const Key('nutrition_section_foods')));
      await _pumpSettleSafe(tester);
      expect(find.byType(TextField), findsOneWidget);
      expect(find.text('Food Library'), findsOneWidget);
      for (final source in ['All Foods', 'Fruits', 'Custom Foods']) {
        expect(find.widgetWithText(ChoiceChip, source), findsOneWidget);
      }
      expect(find.text('All categories'), findsNothing);
      expect(find.text('Breads'), findsNothing);
      expect(find.text('Rice & grains'), findsNothing);
      await tester.enterText(find.byType(TextField), 'banana');
      await _pumpSettleSafe(tester);
      expect(find.text('Banana'), findsOneWidget);
      await tester.tap(find.text('Banana'));
      await _pumpSettleSafe(tester);
      expect(find.byType(FoodDetailPage), findsOneWidget);
      expect(
        find.text(
          'Values are calculated from the canonical per 100 g reference.',
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(FoodDetailPage),
          matching: find.text('89.0 kcal'),
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('150 g'));
      await _pumpSettleSafe(tester);
      expect(find.text('133.5 kcal'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(FoodDetailPage), findsNothing);
      expect(find.byKey(const Key('food_result_banana')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('missing food id renders a useful not-found state', (
    tester,
  ) async {
    await tester.pumpWidget(
      _reducedMotionApp(
        MaterialApp(
          home: FoodDetailPage(
            foodId: 'missing-id',
            repository: const BuiltInFoodRepository(),
          ),
        ),
      ),
    );
    await _pumpSettleSafe(tester);
    expect(find.text('Food not found'), findsOneWidget);
  });

  testWidgets(
    'Nutrition title follows the FitTrack header hierarchy and stays separate',
    (tester) async {
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              appBar: AppBar(title: const Text('FitTrack')),
              body: NutritionPage(repository: const BuiltInFoodRepository()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AppBar), findsOneWidget);
      expect(find.text('FitTrack'), findsOneWidget);
      expect(find.text('Nutrition'), findsOneWidget);
      expect(
        tester.widget<Text>(find.text('Nutrition')).style?.fontSize,
        Theme.of(tester.element(find.text('Nutrition')))
            .textTheme
            .headlineSmall
            ?.fontSize,
      );

      await tester.tap(find.byKey(const Key('nutrition_section_foods')));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
      final switcher = find.byKey(const Key('nutrition_section_switcher'));
      final heading = find.byKey(const Key('nutrition_page_heading'));
      final foodsList = find.byType(ListView).hitTestable().first;
      final switcherRectBefore = tester.getRect(switcher);
      final headingRectBefore = tester.getRect(heading);
      final listViewRect = tester.getRect(foodsList);
      await tester.drag(foodsList, const Offset(0, -500));
      await tester.pumpAndSettle();
      final switcherRectAfter = tester.getRect(switcher);
      expect(find.text('FitTrack'), findsOneWidget);
      expect(find.byType(AppBar), findsOneWidget);
      expect(switcher, findsOneWidget);
      expect(switcherRectAfter.top, closeTo(switcherRectBefore.top, 0.5));
      expect(switcherRectAfter.bottom, closeTo(switcherRectBefore.bottom, 0.5));
      if (heading.evaluate().isNotEmpty) {
        final headingRectAfter = tester.getRect(heading);
        expect(headingRectAfter.top, lessThan(headingRectBefore.top));
        expect(
          headingRectAfter.bottom,
          lessThanOrEqualTo(listViewRect.top + 0.5),
        );
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'library restores source and query after returning from details',
    (tester) async {
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: NutritionPage(repository: const BuiltInFoodRepository()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Foods'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Fruits').first);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'banana');
      await tester.pumpAndSettle();
      await tester.drag(
        find.byType(ListView).hitTestable().first,
        const Offset(0, -250),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Banana'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Banana'), findsOneWidget);
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Fruits').first)
            .selected,
        isTrue,
      );
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'banana',
      );
    },
  );

  testWidgets('older search responses cannot replace the newer query', (
    tester,
  ) async {
    final repository = _ControlledSearchFoodRepository();
    await tester.pumpWidget(
      _reducedMotionApp(
        MaterialApp(
          theme: AppTheme.light,
          home: NutritionPage(repository: repository),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Foods'));
    await tester.pumpAndSettle();
    final search = find.byType(TextField);
    await tester.enterText(search, 'banana');
    await tester.pump(const Duration(milliseconds: 300));
    expect(repository.pending, contains('banana'));
    await tester.enterText(search, 'mango');
    await tester.pump(const Duration(milliseconds: 300));
    expect(repository.pending, contains('mango'));

    repository.complete('mango');
    await tester.pumpAndSettle();
    expect(find.text('Mango'), findsOneWidget);
    repository.complete('banana');
    await tester.pumpAndSettle();
    expect(find.text('Mango'), findsOneWidget);
    expect(find.text('Banana'), findsNothing);
  });

  testWidgets('library supports dark appearance on narrow layouts', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      _reducedMotionApp(
        MaterialApp(
          theme: AppTheme.dark,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: NutritionPage(repository: const BuiltInFoodRepository()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Foods'));
    await tester.pumpAndSettle();
    expect(find.text('Food Library'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Banana'),
      240,
      scrollable: find
          .descendant(
            of: find.byType(ListView).last,
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.text('Banana'), findsOneWidget);
    expect(
      Theme.of(tester.element(find.byType(NutritionPage))).brightness,
      Brightness.dark,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('food results emphasize energy and label macro units', (
    tester,
  ) async {
    await tester.pumpWidget(
      _reducedMotionApp(
        MaterialApp(
          theme: AppTheme.light,
          home: NutritionPage(repository: const BuiltInFoodRepository()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Foods'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('food_result_energy_banana')), findsOneWidget);
    expect(find.text('89.0 kcal'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('food_result_banana')),
        matching: find.text('Protein'),
      ),
      findsOneWidget,
    );
    expect(find.text('1.1 g'), findsOneWidget);
    expect(find.text('Per 100 g reference'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'long name and unavailable nutrients remain readable at narrow width',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final name = 'Reference food with a deliberately long descriptive name';
      final food = FoodItem(
        id: 'reference-food',
        englishName: name,
        category: FoodCategory.fruits,
        description: 'No nutrition source was supplied for this item.',
        nutrition: null,
        servings: const [],
        isBuiltIn: true,
        aliases: const [],
        provenance: FoodProvenance(
          sourceName: 'Legacy catalog',
          sourceReference: 'Unavailable',
          quality: FoodDataQuality.unavailable,
          notes: 'Nutrition values are unavailable.',
        ),
      );
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.dark,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(1.7)),
              child: child!,
            ),
            home: NutritionPage(repository: _FoodListRepository([food])),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Foods'));
      await tester.pumpAndSettle();
      expect(find.text(name), findsOneWidget);
      expect(find.text('Nutrition not reported'), findsOneWidget);
      expect(find.textContaining('kcal'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('custom food actions remain owner-scoped and confirmed', (
    tester,
  ) async {
    final repository = _LibraryCustomRepository();
    await tester.pumpWidget(
      _reducedMotionApp(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(body: NutritionPage(repository: repository)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Foods'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create custom food'));
    await tester.pumpAndSettle();
    expect(find.byType(CustomFoodFormPage), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Custom Foods'));
    await tester.pumpAndSettle();

    expect(find.text('Custom sample'), findsOneWidget);
    expect(find.text('Custom food'), findsOneWidget);
    await tester.tap(find.byTooltip('Custom food actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    expect(find.byType(CustomFoodFormPage), findsOneWidget);
    expect(find.text('Edit custom food'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Custom food actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Delete custom food?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(repository.deleteCalls, 0);
    expect(find.text('Custom sample'), findsOneWidget);

    await tester.tap(find.byTooltip('Custom food actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(repository.deleteCalls, 1);
    expect(find.text('Custom sample'), findsNothing);
  });

  testWidgets(
    'search hint references catalog fruits instead of missing staples',
    (tester) async {
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: NutritionPage(repository: const BuiltInFoodRepository()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('nutrition_section_foods')));
      await tester.pumpAndSettle();

      final hint = tester
          .widget<TextField>(find.byType(TextField))
          .decoration
          ?.hintText;
      expect(hint, contains('banana'));
      expect(hint, contains('mango'));
      expect(hint, contains('kela'));
      expect(hint, isNot(contains('chapati')));
      expect(hint, isNot(contains('daal')));
    },
  );

  testWidgets(
    'superseded load-more request resets loading state when source changes',
    (tester) async {
      final repository = _ControlledPaginationRepository();
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: NutritionPage(repository: repository),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('nutrition_section_foods')));
      await tester.pumpAndSettle();

      final loadMore = find.widgetWithText(OutlinedButton, 'Load more');
      await tester.ensureVisible(loadMore);
      await tester.pumpAndSettle();
      await tester.tap(loadMore);
      await tester.pump();
      expect(find.text('Loading…'), findsOneWidget);

      await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Fruits'));
      // Stale load-more spinner is intentionally pending; pump once instead of settling.
      await tester.pump();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Fruits'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(loadMore);
      await tester.pumpAndSettle();
      final loadMoreButton = tester.widget<OutlinedButton>(loadMore);
      expect(loadMoreButton.onPressed, isNotNull);

      repository.staleLoadMore!.complete(
        FoodPage(foods: [repository.foods[30]], totalCount: 35, offset: 30),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('load-more deduplicates repeated food ids across pages', (
    tester,
  ) async {
    final repository = _DuplicatePageRepository();
    await tester.pumpWidget(
      _reducedMotionApp(
        MaterialApp(
          theme: AppTheme.light,
          home: NutritionPage(repository: repository),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('nutrition_section_foods')));
    await tester.pumpAndSettle();

    final loadMore = find.widgetWithText(OutlinedButton, 'Load more');
    await tester.ensureVisible(loadMore);
    await tester.pumpAndSettle();
    await tester.tap(loadMore);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('food_result_food-29')), findsOneWidget);
    expect(find.byKey(const Key('food_result_food-30')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'replacing FoodRepository resets results and stale error state without refreshVersion change',
    (tester) async {
      final repoA = _FoodListRepository([
        _namedFood('repo-a', 'Repo A Food'),
      ], customUnavailable: true);
      final repoB = _FoodListRepository([_namedFood('repo-b', 'Repo B Food')]);
      final repository = ValueNotifier<FoodRepository>(repoA);
      addTearDown(repository.dispose);

      await tester.pumpWidget(
        ValueListenableBuilder<FoodRepository>(
          valueListenable: repository,
          builder: (context, current, _) => _reducedMotionApp(
            MaterialApp(
              theme: AppTheme.light,
              home: NutritionPage(repository: current, refreshVersion: 0),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('nutrition_section_foods')));
      await tester.pumpAndSettle();
      expect(find.text('Repo A Food'), findsOneWidget);
      expect(
        find.textContaining(
          'Built-in foods remain available while custom foods cannot be loaded.',
        ),
        findsOneWidget,
      );

      repository.value = repoB;
      await tester.pumpAndSettle();
      expect(find.text('Repo A Food'), findsNothing);
      expect(
        find.textContaining(
          'Built-in foods remain available while custom foods cannot be loaded.',
        ),
        findsNothing,
      );
      expect(find.text('Repo B Food'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'unowned custom foods hide actions and pending delete guards duplicates with error styling',
    (tester) async {
      final repository = _LibraryCustomRepository()
        ..foods.add(
          _customFood(
            id: '123e4567-e89b-42d3-a456-426614174001',
            name: 'Other user food',
            ownerUserId: '123e4567-e89b-42d3-a456-426614174002',
          ),
        )
        ..pendingDelete = Completer<CustomFoodResult<void>>();
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(body: NutritionPage(repository: repository)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('nutrition_section_foods')));
      await tester.pumpAndSettle();

      final otherCard = find.byKey(
        const Key('food_result_123e4567-e89b-42d3-a456-426614174001'),
      );
      expect(otherCard, findsOneWidget);
      expect(
        find.descendant(
          of: otherCard,
          matching: find.byTooltip('Custom food actions'),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: otherCard,
          matching: find.byIcon(Icons.chevron_right),
        ),
        findsOneWidget,
      );

      final ownedCard = find.byKey(
        const Key('food_result_123e4567-e89b-42d3-a456-426614174000'),
      );
      await tester.tap(
        find.descendant(
          of: ownedCard,
          matching: find.byTooltip('Custom food actions'),
        ),
      );
      await tester.pumpAndSettle();
      final menuDelete = find.text('Delete');
      final menuColors = Theme.of(tester.element(menuDelete)).colorScheme;
      expect(tester.widget<Text>(menuDelete).style?.color, menuColors.error);

      await tester.tap(menuDelete);
      await tester.pumpAndSettle();
      final confirmDelete = find.widgetWithText(FilledButton, 'Delete');
      final dialogColors = Theme.of(tester.element(confirmDelete)).colorScheme;
      final confirmButton = tester.widget<FilledButton>(confirmDelete);
      expect(
        confirmButton.style?.backgroundColor?.resolve(const {}),
        dialogColors.error,
      );
      expect(
        confirmButton.style?.foregroundColor?.resolve(const {}),
        dialogColors.onError,
      );

      await tester.tap(confirmDelete);
      await tester.pump();
      expect(repository.deleteCalls, 1);
      expect(
        find.descendant(
          of: ownedCard,
          matching: find.byTooltip('Custom food actions'),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: ownedCard,
          matching: find.byType(CircularProgressIndicator),
        ),
        findsOneWidget,
      );

      repository.pendingDelete!.complete(const CustomFoodSuccess(null));
      await tester.pumpAndSettle();
      expect(find.text('Custom sample'), findsNothing);
      expect(find.text('Custom food deleted.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'returning from food detail refreshes the library only after a mutation',
    (tester) async {
      final repository = _LibraryCustomRepository();
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(body: NutritionPage(repository: repository)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('nutrition_section_foods')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Custom Foods'));
      await tester.pumpAndSettle();
      final browseCallsAfterLoad = repository.browseCalls;

      await tester.tap(find.text('Custom sample'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(repository.browseCalls, browseCallsAfterLoad);

      await tester.tap(find.text('Custom sample'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(repository.browseCalls, browseCallsAfterLoad + 1);
      expect(find.text('Custom sample'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'foods view aligns gutters, separates heading hierarchy, and exposes accessibility semantics',
    (tester) async {
      tester.view.physicalSize = const Size(1024, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final semanticsHandle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: AppTheme.light,
              home: NutritionPage(repository: const BuiltInFoodRepository()),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('nutrition_section_foods')));
        await tester.pumpAndSettle();

        // Gutter alignment with Nutrition top heading (centered on wide screens).
        final nutritionLeft = tester
            .getRect(find.byKey(const Key('nutrition_page_heading')))
            .left;
        final libraryLeft = tester.getRect(find.text('Food Library')).left;
        expect(libraryLeft, closeTo(nutritionLeft, 0.5));

        // Compact viewports (< 600 px) use AppSpacing.md (16 px) horizontal gutter.
        for (final narrowWidth in const [320.0, 390.0]) {
          tester.view.physicalSize = Size(narrowWidth, 844);
          await tester.pumpAndSettle();
          expect(
            tester.getRect(find.text('Food Library')).left,
            closeTo(AppSpacing.md, 0.5),
            reason: 'width=$narrowWidth',
          );
        }

        // Breakpoint viewport (600 px) uses AppSpacing.lg (24 px) horizontal gutter.
        tester.view.physicalSize = const Size(600, 800);
        await tester.pumpAndSettle();
        expect(
          tester.getRect(find.text('Food Library')).left,
          closeTo(AppSpacing.lg, 0.5),
        );
        tester.view.physicalSize = const Size(1024, 800);
        await tester.pumpAndSettle();

        // Non-competing heading hierarchy (Food Library < Nutrition).
        final nutritionSize = tester
            .widget<Text>(find.byKey(const Key('nutrition_page_heading')))
            .style!
            .fontSize!;
        final librarySize = tester
            .widget<Text>(find.text('Food Library'))
            .style!
            .fontSize!;
        expect(librarySize, lessThan(nutritionSize));
        expect(find.byType(SectionHeader), findsOneWidget);

        // Single search field label without redundant heading.
        expect(find.text('Search foods'), findsOneWidget);

        // Heading semantics.
        expect(
          tester
              .getSemantics(find.byKey(const Key('nutrition_page_heading')))
              .getSemanticsData()
              .flagsCollection
              .isHeader,
          isTrue,
        );
        expect(
          tester
              .getSemantics(find.text('Food Library'))
              .getSemanticsData()
              .flagsCollection
              .isHeader,
          isTrue,
        );
        expect(
          tester
              .getSemantics(find.text('Food source'))
              .getSemanticsData()
              .flagsCollection
              .isHeader,
          isTrue,
        );

        // Merged Energy semantics and card button summary.
        expect(
          tester
              .getSemantics(find.byKey(const Key('food_result_energy_banana')))
              .getSemanticsData()
              .label,
          contains('89.0 kcal'),
        );
        expect(find.text('89.0 kcal'), findsOneWidget);
        expect(tester.takeException(), isNull);
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    'foods view uses state-specific icons for error, empty custom, and empty search',
    (tester) async {
      final repository = _RefreshableFoodRepository()..failBrowse = true;
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: NutritionPage(repository: repository),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('nutrition_section_foods')));
      await tester.pumpAndSettle();
      expect(find.text('Foods could not be loaded'), findsOneWidget);
      expect(find.byIcon(Icons.cloud_off_outlined), findsOneWidget);
      expect(find.byIcon(Icons.search_off), findsNothing);

      repository.failBrowse = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ChoiceChip, 'Custom Foods'));
      await tester.pumpAndSettle();
      expect(find.text('No custom foods yet'), findsOneWidget);
      expect(find.byIcon(Icons.restaurant_menu_outlined), findsOneWidget);
      expect(find.byIcon(Icons.search_off), findsNothing);

      await tester.tap(find.widgetWithText(ChoiceChip, 'All Foods'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'zzzz-not-found');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.text('No matching foods'), findsOneWidget);
      expect(find.byIcon(Icons.search_off), findsOneWidget);
    },
  );

  testWidgets(
    'food cards form two columns on wide screens and stack on phones',
    (tester) async {
      tester.view.physicalSize = const Size(1024, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: NutritionPage(repository: const BuiltInFoodRepository()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('nutrition_section_foods')));
      await tester.pumpAndSettle();

      // Built-in catalog sorts alphabetically: Apple (col 0), Banana (col 1).
      final appleWide = tester.getRect(
        find.byKey(const Key('food_result_apple')),
      );
      final bananaWide = tester.getRect(
        find.byKey(const Key('food_result_banana')),
      );
      expect(bananaWide.top, closeTo(appleWide.top, 0.5));
      expect(bananaWide.left, greaterThan(appleWide.right));

      tester.view.physicalSize = const Size(360, 780);
      await tester.pumpAndSettle();
      final appleNarrow = tester.getRect(
        find.byKey(const Key('food_result_apple')),
      );
      final bananaNarrow = tester.getRect(
        find.byKey(const Key('food_result_banana')),
      );
      expect(bananaNarrow.top, greaterThan(appleNarrow.bottom));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'paginated foods show loaded count alongside total and format large energy values',
    (tester) async {
      final repository = _ControlledPaginationRepository();
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: NutritionPage(repository: repository),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('nutrition_section_foods')));
      await tester.pumpAndSettle();

      expect(find.text('35 foods found'), findsOneWidget);
      expect(find.text('Showing 30 of 35'), findsOneWidget);

      final highEnergyFood = FoodItem(
        id: '123e4567-e89b-42d3-a456-426614174003',
        englishName: 'Concentrated oil sample',
        category: FoodCategory.ingredients,
        description: 'Large energy formatting check.',
        nutrition: FoodNutrition(
          caloriesKcal: 12345,
          proteinG: 0,
          carbohydratesG: 0,
          fatG: 100,
        ),
        servings: const [],
        isBuiltIn: false,
        ownerUserId: '123e4567-e89b-42d3-a456-426614174000',
        aliases: const [],
        provenance: FoodProvenance(
          sourceName: 'Test catalog',
          sourceReference: 'Fixture',
          quality: FoodDataQuality.userProvided,
          notes: 'Test data only.',
        ),
        createdAt: DateTime.utc(2026, 12, 18),
        updatedAt: DateTime.utc(2026, 12, 18),
      );
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: NutritionPage(
              repository: _FoodListRepository([highEnergyFood]),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('nutrition_section_foods')));
      await tester.pumpAndSettle();
      expect(find.text('12,345.0 kcal'), findsOneWidget);
      expect(find.text('Showing 1 of 1'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('foods initial load uses AppLoadingIndicator with live region', (
    tester,
  ) async {
    final semanticsHandle = tester.ensureSemantics();
    try {
      final repository = _DelayedFoodRepository();
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: NutritionPage(repository: repository),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('nutrition_section_foods')));
      await tester.pump();
      final loadingIndicator = find.byType(AppLoadingIndicator);
      expect(loadingIndicator, findsOneWidget);
      expect(find.text('Loading foods…'), findsOneWidget);
      expect(
        tester
            .getSemantics(loadingIndicator)
            .getSemanticsData()
            .flagsCollection
            .isLiveRegion,
        isTrue,
      );
      repository.completer.complete(
        FoodPage(foods: const [], totalCount: 0, offset: 0),
      );
      await tester.pumpAndSettle();
    } finally {
      semanticsHandle.dispose();
    }
  });

  testWidgets('source badge is filled while category badge is outlined', (
    tester,
  ) async {
    await tester.pumpWidget(
      _reducedMotionApp(
        MaterialApp(
          theme: AppTheme.light,
          home: NutritionPage(repository: const BuiltInFoodRepository()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('nutrition_section_foods')));
    await tester.pumpAndSettle();

    final bananaCard = find.byKey(const Key('food_result_banana'));
    expect(
      find.descendant(of: bananaCard, matching: find.text('Built-in fruit')),
      findsNothing,
    );
    expect(
      find.descendant(
        of: bananaCard,
        matching: find.byIcon(Icons.eco_outlined),
      ),
      findsOneWidget,
    );
    final sourceContainer = tester.widget<Container>(
      find
          .ancestor(
            of: find.descendant(
              of: bananaCard,
              matching: find.text('Built-in'),
            ),
            matching: find.byType(Container),
          )
          .first,
    );
    final categoryContainer = tester.widget<Container>(
      find
          .ancestor(
            of: find.descendant(of: bananaCard, matching: find.text('Fruits')),
            matching: find.byType(Container),
          )
          .first,
    );
    final sourceDec = sourceContainer.decoration as BoxDecoration;
    final categoryDec = categoryContainer.decoration as BoxDecoration;
    final colors = Theme.of(tester.element(bananaCard)).colorScheme;
    expect(sourceDec.color, colors.secondaryContainer);
    expect(sourceDec.border, isNull);
    expect(categoryDec.color, Colors.transparent);
    expect(categoryDec.border, isNotNull);
  });

  testWidgets(
    'food card semantics consolidate built-in cards and keep custom actions focusable',
    (tester) async {
      final semanticsHandle = tester.ensureSemantics();
      try {
        List<String> collectLabels(SemanticsNode root) {
          final labels = <String>[];
          void visit(SemanticsNode node) {
            final data = node.getSemanticsData();
            if (data.label.isNotEmpty) labels.add(data.label);
            node.visitChildren((child) {
              visit(child);
              return true;
            });
          }

          visit(root);
          return labels;
        }

        List<String> collectTooltips(SemanticsNode root) {
          final tooltips = <String>[];
          void visit(SemanticsNode node) {
            final data = node.getSemanticsData();
            if (data.tooltip.isNotEmpty) tooltips.add(data.tooltip);
            node.visitChildren((child) {
              visit(child);
              return true;
            });
          }

          visit(root);
          return tooltips;
        }

        SemanticsNode? findButtonNode(SemanticsNode root) {
          if (root.getSemanticsData().flagsCollection.isButton) return root;
          SemanticsNode? found;
          root.visitChildren((child) {
            found ??= findButtonNode(child);
            return found == null;
          });
          return found;
        }

        int countOccurrences(List<String> values, String needle) => values.fold(
          0,
          (total, value) => total + needle.allMatches(value).length,
        );

        // Built-in card (Banana) exposes a single concise semantic button stop.
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: AppTheme.light,
              home: NutritionPage(repository: const BuiltInFoodRepository()),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('nutrition_section_foods')));
        await tester.pumpAndSettle();

        final bananaRoot = tester.getSemantics(
          find.byKey(const Key('food_result_banana')),
        );
        final bananaLabels = collectLabels(bananaRoot);
        expect(bananaLabels, hasLength(1));
        expect(countOccurrences(bananaLabels, 'Banana'), 1);
        expect(countOccurrences(bananaLabels, 'Built-in'), 1);
        expect(countOccurrences(bananaLabels, 'Built-in fruit'), 0);
        expect(countOccurrences(bananaLabels, 'Fruits'), 1);
        expect(countOccurrences(bananaLabels, 'Per 100 g reference'), 1);
        expect(countOccurrences(bananaLabels, 'Typical serving: 118 g'), 1);
        expect(countOccurrences(bananaLabels, 'Energy 89.0 kcal'), 1);
        expect(countOccurrences(bananaLabels, 'Protein 1.1 g'), 1);
        expect(countOccurrences(bananaLabels, 'Carbohydrates 22.8 g'), 1);
        expect(countOccurrences(bananaLabels, 'Fat 0.3 g'), 1);
        final bananaButton = findButtonNode(bananaRoot);
        expect(bananaButton, isNotNull);
        expect(bananaButton!.getSemanticsData().hint, 'Open food details');

        // Manageable custom card has one summary button plus an independently focusable menu.
        final repository = _LibraryCustomRepository();
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: AppTheme.light,
              home: Scaffold(body: NutritionPage(repository: repository)),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('nutrition_section_foods')));
        await tester.pumpAndSettle();

        final customCardFinder = find.byKey(
          const Key('food_result_123e4567-e89b-42d3-a456-426614174000'),
        );
        final customRoot = tester.getSemantics(customCardFinder);
        final customLabels = collectLabels(customRoot);
        final customTooltips = collectTooltips(customRoot);
        expect(customLabels, hasLength(1));
        expect(countOccurrences(customLabels, 'Custom sample'), 1);
        expect(countOccurrences(customLabels, 'Custom food'), 1);
        expect(
          countOccurrences(customLabels, FoodCategory.ingredients.label),
          1,
        );
        expect(countOccurrences(customLabels, 'Per 100 g reference'), 1);
        expect(countOccurrences(customLabels, 'Typical serving'), 0);
        expect(countOccurrences(customLabels, 'Energy 100.0 kcal'), 1);
        expect(countOccurrences(customLabels, 'Protein 5.0 g'), 1);
        expect(countOccurrences(customLabels, 'Carbohydrates 10.0 g'), 1);
        expect(countOccurrences(customLabels, 'Fat 2.0 g'), 1);
        expect(countOccurrences(customTooltips, 'Custom food actions'), 1);

        final menuSemantics = tester
            .getSemantics(
              find.descendant(
                of: customCardFinder,
                matching: find.byTooltip('Custom food actions'),
              ),
            )
            .getSemanticsData();
        expect(menuSemantics.flagsCollection.isButton, isTrue);
        expect(menuSemantics.tooltip, 'Custom food actions');
        expect(tester.takeException(), isNull);
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    'food library heading and create button share a centered row on wide screens and stack cleanly on narrow phones',
    (tester) async {
      final repository = _LibraryCustomRepository();
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(body: NutritionPage(repository: repository)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('nutrition_section_foods')));
      await tester.pumpAndSettle();

      final headingFinder = find.text('Food Library');
      final buttonFinder = find.widgetWithText(
        FilledButton,
        'Create custom food',
      );
      final searchFinder = find.byType(TextField);

      final buttonWidget = tester.widget<FilledButton>(buttonFinder);
      expect(
        buttonWidget.style?.minimumSize?.resolve(const <WidgetState>{}),
        const Size(AppSizes.minimumTapTarget, 36),
      );
      expect(
        buttonWidget.style?.padding?.resolve(const <WidgetState>{}),
        const EdgeInsets.symmetric(horizontal: 14, vertical: AppSpacing.xs),
      );
      expect(buttonWidget.style?.tapTargetSize, MaterialTapTargetSize.padded);
      final buttonIcon = tester.widget<Icon>(
        find.descendant(of: buttonFinder, matching: find.byIcon(Icons.add)),
      );
      expect(buttonIcon.size, 16);

      for (final size in const [
        Size(1024, 800),
        Size(768, 1024),
        Size(500, 800),
      ]) {
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();

        final headingRect = tester.getRect(headingFinder);
        final buttonRect = tester.getRect(buttonFinder);
        final searchRect = tester.getRect(searchFinder);

        expect(find.byType(SectionHeader), findsOneWidget);
        expect(headingRect.left, closeTo(searchRect.left, 0.5));
        expect(buttonRect.right, closeTo(searchRect.right, 0.5));
        expect(buttonRect.left, greaterThanOrEqualTo(headingRect.right));
        expect(buttonRect.center.dy, closeTo(headingRect.center.dy, 1.0));
        expect(tester.takeException(), isNull);
      }

      // 600 px breakpoint uses 24 px outer gutters while keeping inline header alignment.
      tester.view.physicalSize = const Size(600, 800);
      await tester.pumpAndSettle();
      final tabletHeading = tester.getRect(headingFinder);
      final tabletButton = tester.getRect(buttonFinder);
      final tabletSearch = tester.getRect(searchFinder);
      expect(tabletHeading.left, closeTo(AppSpacing.lg, 0.5));
      expect(tabletButton.right, closeTo(600 - AppSpacing.lg, 0.5));
      expect(tabletHeading.left, closeTo(tabletSearch.left, 0.5));
      expect(tabletButton.center.dy, closeTo(tabletHeading.center.dy, 1.0));
      expect(tester.takeException(), isNull);

      // Narrow phone (< 600 px) uses 16 px gutter and stacks cleanly with left alignment.
      tester.view.physicalSize = const Size(360, 800);
      await tester.pumpAndSettle();
      final phoneHeading = tester.getRect(headingFinder);
      final phoneButton = tester.getRect(buttonFinder);
      expect(phoneHeading.left, closeTo(AppSpacing.md, 0.5));
      expect(phoneButton.left, closeTo(AppSpacing.md, 0.5));
      expect(phoneButton.top, greaterThan(phoneHeading.bottom));
      expect(tester.takeException(), isNull);

      // High text scale on narrowest viewport stays overflow-free.
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.dark,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(1.8)),
              child: child!,
            ),
            home: Scaffold(body: NutritionPage(repository: repository)),
          ),
        ),
      );
      tester.view.physicalSize = const Size(320, 568);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('nutrition_section_foods')));
      await tester.pumpAndSettle();
      final scaledHeading = tester.getRect(headingFinder);
      final scaledButton = tester.getRect(buttonFinder);
      expect(scaledHeading.left, closeTo(AppSpacing.md, 0.5));
      expect(scaledButton.left, closeTo(AppSpacing.md, 0.5));
      expect(scaledButton.top, greaterThan(scaledHeading.bottom));
      expect(tester.takeException(), isNull);

      // Existing custom-food creation flow remains intact.
      await tester.ensureVisible(buttonFinder);
      await tester.pumpAndSettle();
      await tester.tap(buttonFinder);
      await tester.pumpAndSettle();
      expect(find.byType(CustomFoodFormPage), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'built-in food cards omit Urdu names while preserving search, navigation, and custom food local names',
    (tester) async {
      final semanticsHandle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: AppTheme.light,
              home: const Scaffold(
                body: NutritionPage(repository: BuiltInFoodRepository()),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('nutrition_section_foods')));
        await tester.pumpAndSettle();

        expect(
          find.descendant(
            of: find.byKey(const Key('food_result_apple')),
            matching: find.text('Apple'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('food_result_banana')),
            matching: find.text('Banana'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('food_result_mango')),
            matching: find.text('Mango'),
          ),
          findsOneWidget,
        );
        expect(find.text('سیب'), findsNothing);
        expect(find.text('کیلا'), findsNothing);
        expect(find.text('آم'), findsNothing);
        expect(
          find.bySemanticsLabel(RegExp(r'^Apple, Built-in,')),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel(RegExp(r'^Banana, Built-in,')),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel(RegExp(r'^Mango, Built-in,')),
          findsOneWidget,
        );
        expect(find.bySemanticsLabel(RegExp(r'سیب')), findsNothing);
        expect(find.bySemanticsLabel(RegExp(r'کیلا')), findsNothing);
        expect(find.bySemanticsLabel(RegExp(r'آم')), findsNothing);

        // Built-in English titles stay vertically centered with their icons.
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        for (final size in const [Size(1024, 800), Size(360, 800)]) {
          tester.view.physicalSize = size;
          await tester.pumpAndSettle();
          for (final entry in const [
            ('apple', 'Apple'),
            ('banana', 'Banana'),
            ('mango', 'Mango'),
          ]) {
            final card = find.byKey(Key('food_result_${entry.$1}'));
            final titleRect = tester.getRect(
              find.descendant(of: card, matching: find.text(entry.$2)),
            );
            final iconWell = find
                .ancestor(
                  of: find
                      .descendant(
                        of: card,
                        matching: find.byIcon(Icons.eco_outlined),
                      )
                      .first,
                  matching: find.byType(Container),
                )
                .first;
            final iconWellRect = tester.getRect(iconWell);
            expect(titleRect.center.dy, closeTo(iconWellRect.center.dy, 1.0));
          }
          expect(tester.takeException(), isNull);
        }

        // Underlying Urdu search still matches Apple.
        await tester.enterText(find.byType(TextField), 'سیب');
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('food_result_apple')), findsOneWidget);
        expect(find.byKey(const Key('food_result_banana')), findsNothing);
        expect(find.byKey(const Key('food_result_mango')), findsNothing);
        expect(find.text('سیب'), findsOneWidget); // Search input only.
        expect(
          find.descendant(
            of: find.byKey(const Key('food_result_apple')),
            matching: find.text('سیب'),
          ),
          findsNothing,
        );

        // Tapping a built-in card still opens Food Details.
        await tester.tap(find.byKey(const Key('food_result_apple')));
        await _pumpSettleSafe(tester);
        expect(find.byType(FoodDetailPage), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const Key('food_detail_header_motion_backdrop')),
            matching: find.text('Apple'),
          ),
          findsOneWidget,
        );

        // Custom-food cards retain their localName display and top alignment.
        final now = DateTime.utc(2026, 12, 18);
        final customWithLocal = FoodItem(
          id: '123e4567-e89b-42d3-a456-426614174010',
          englishName: 'Lentils',
          localName: 'دال',
          category: FoodCategory.lentils,
          description: 'Custom food retaining local name.',
          nutrition: FoodNutrition(
            caloriesKcal: 116,
            proteinG: 9,
            carbohydratesG: 20,
            fatG: 0.4,
          ),
          servings: const [],
          isBuiltIn: false,
          ownerUserId: '123e4567-e89b-42d3-a456-426614174000',
          aliases: const ['daal'],
          provenance: FoodProvenance(
            sourceName: 'User provided',
            sourceReference: 'Custom entry',
            quality: FoodDataQuality.userProvided,
            notes: 'Not independently verified.',
          ),
          createdAt: now,
          updatedAt: now,
        );
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              key: const ValueKey('custom_local_name_app'),
              theme: AppTheme.light,
              home: Scaffold(
                body: NutritionPage(
                  repository: _FoodListRepository([customWithLocal]),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('nutrition_section_foods')));
        await tester.pumpAndSettle();
        final customCard = find.byKey(Key('food_result_${customWithLocal.id}'));
        final customTitleRect = tester.getRect(
          find.descendant(of: customCard, matching: find.text('Lentils')),
        );
        final customIconWellRect = tester.getRect(
          find
              .ancestor(
                of: find
                    .descendant(
                      of: customCard,
                      matching: find.byIcon(Icons.restaurant_menu_outlined),
                    )
                    .first,
                matching: find.byType(Container),
              )
              .first,
        );
        expect(customTitleRect.top, closeTo(customIconWellRect.top, 1.0));
        expect(
          find.descendant(of: customCard, matching: find.text('دال')),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel(RegExp(r'^Lentils, دال, Custom food,')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    'built-in cards suppress boilerplate per-100 g description while preserving custom descriptions and removing redundant Details hint',
    (tester) async {
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: const Scaffold(
              body: NutritionPage(repository: BuiltInFoodRepository()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('nutrition_section_foods')));
      await tester.pumpAndSettle();

      expect(
        find.text('Nutrition values are reported per 100 g edible portion.'),
        findsNothing,
      );
      for (final id in const ['apple', 'banana', 'mango']) {
        final card = find.byKey(Key('food_result_$id'));
        expect(
          find.descendant(of: card, matching: find.text('Per 100 g reference')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: card, matching: find.text('Built-in')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: card, matching: find.text('Built-in fruit')),
          findsNothing,
        );
        expect(
          find.descendant(of: card, matching: find.byIcon(Icons.eco_outlined)),
          findsOneWidget,
        );
      }

      final customRepo = _LibraryCustomRepository();
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            key: const ValueKey('custom_description_app'),
            theme: AppTheme.light,
            home: Scaffold(body: NutritionPage(repository: customRepo)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('nutrition_section_foods')));
      await tester.pumpAndSettle();

      final customCard = find.byKey(
        const Key('food_result_123e4567-e89b-42d3-a456-426614174000'),
      );
      expect(
        find.descendant(
          of: customCard,
          matching: find.text('A user-entered food.'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: customCard, matching: find.text('Details')),
        findsNothing,
      );
      expect(
        find.descendant(
          of: customCard,
          matching: find.textContaining('Typical serving'),
        ),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'built-in cards derive typical serving from FoodServing data and handle missing servings gracefully',
    (tester) async {
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: const Scaffold(
              body: NutritionPage(repository: BuiltInFoodRepository()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('nutrition_section_foods')));
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byKey(const Key('food_result_apple')),
          matching: find.text('Typical serving: 182 g'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('food_result_banana')),
          matching: find.text('Typical serving: 118 g'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('food_result_mango')),
          matching: find.text('Typical serving: 165 g'),
        ),
        findsOneWidget,
      );

      final customServingBuiltIn = FoodItem(
        id: 'test-plum',
        englishName: 'Plum',
        category: FoodCategory.fruits,
        description: 'Nutrition values are reported per 100 g edible portion.',
        nutrition: FoodNutrition(
          caloriesKcal: 46,
          proteinG: 0.7,
          carbohydratesG: 11.4,
          fatG: 0.3,
        ),
        servings: [
          FoodServing(id: 'piece', label: '1 piece', weightGrams: 66.5),
        ],
        isBuiltIn: true,
        aliases: const [],
        provenance: FoodProvenance(
          sourceName: 'Test catalog',
          sourceReference: 'Fixture',
          quality: FoodDataQuality.reference,
          notes: 'Test data only.',
        ),
      );
      final noServingBuiltIn = _namedFood('no-serving', 'Berry mix');
      final now = DateTime.utc(2026, 12, 18);
      final customWithServing = FoodItem(
        id: '123e4567-e89b-42d3-a456-426614174011',
        englishName: 'Custom bar',
        category: FoodCategory.snacks,
        description: 'Homemade oat bar.',
        nutrition: FoodNutrition(
          caloriesKcal: 210,
          proteinG: 8,
          carbohydratesG: 26,
          fatG: 8,
        ),
        servings: [FoodServing(id: 'bar', label: '1 bar', weightGrams: 55)],
        isBuiltIn: false,
        ownerUserId: '123e4567-e89b-42d3-a456-426614174000',
        aliases: const [],
        provenance: FoodProvenance(
          sourceName: 'User provided',
          sourceReference: 'Custom entry',
          quality: FoodDataQuality.userProvided,
          notes: 'Test only.',
        ),
        createdAt: now,
        updatedAt: now,
      );

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            key: const ValueKey('dynamic_servings_app'),
            theme: AppTheme.light,
            home: Scaffold(
              body: NutritionPage(
                repository: _FoodListRepository([
                  customServingBuiltIn,
                  noServingBuiltIn,
                  customWithServing,
                ]),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('nutrition_section_foods')));
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byKey(const Key('food_result_test-plum')),
          matching: find.text('Typical serving: 66.5 g'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('food_result_no-serving')),
          matching: find.textContaining('Typical serving'),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byKey(Key('food_result_${customWithServing.id}')),
          matching: find.textContaining('Typical serving'),
        ),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'refined food cards stay aligned and overflow-free across responsive widths and dark mode',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final shortBuiltIn = builtInFoodCatalog.first; // Banana (no description)
      final tallerCustom = FoodItem(
        id: '123e4567-e89b-42d3-a456-426614174012',
        englishName: 'Spiced roasted chickpeas with herbs',
        category: FoodCategory.snacks,
        description: 'A longer two-line custom description used to confirm equal-height paired card alignment on wide screens.',
        nutrition: FoodNutrition(
          caloriesKcal: 364,
          proteinG: 19.3,
          carbohydratesG: 60.7,
          fatG: 6.0,
        ),
        servings: const [],
        isBuiltIn: false,
        ownerUserId: '123e4567-e89b-42d3-a456-426614174000',
        aliases: const [],
        provenance: FoodProvenance(
          sourceName: 'User provided',
          sourceReference: 'Custom entry',
          quality: FoodDataQuality.userProvided,
          notes: 'Test data only.',
        ),
        createdAt: DateTime.utc(2026, 12, 18),
        updatedAt: DateTime.utc(2026, 12, 18),
      );
      final repository = _FoodListRepository([shortBuiltIn, tallerCustom]);

      for (final size in const [
        Size(360, 780),
        Size(390, 844),
        Size(600, 800),
        Size(720, 800),
        Size(1024, 800),
      ]) {
        tester.view.physicalSize = size;
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              key: ValueKey('responsive_${size.width.toInt()}'),
              theme: size.width == 360 ? AppTheme.dark : AppTheme.light,
              home: Scaffold(body: NutritionPage(repository: repository)),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('nutrition_section_foods')));
        await tester.pumpAndSettle();

        final bananaCard = find.byKey(const Key('food_result_banana'));
        await tester.ensureVisible(bananaCard);
        await tester.pumpAndSettle();

        // Inline energy bar keeps label and value aligned.
        final energyLabel = tester.getRect(
          find.descendant(of: bananaCard, matching: find.text('Energy')),
        );
        final energyValue = tester.getRect(
          find.descendant(of: bananaCard, matching: find.text('89.0 kcal')),
        );
        expect(energyLabel.center.dy, closeTo(energyValue.center.dy, 2.0));

        // Macro labels share a single aligned row at 360 px and wider.
        final proteinTop = tester
            .getRect(
              find.descendant(of: bananaCard, matching: find.text('Protein')),
            )
            .top;
        final carbsTop = tester
            .getRect(
              find.descendant(
                of: bananaCard,
                matching: find.text('Carbohydrates'),
              ),
            )
            .top;
        final fatTop = tester
            .getRect(
              find.descendant(of: bananaCard, matching: find.text('Fat')),
            )
            .top;
        expect(carbsTop, closeTo(proteinTop, 1.0));
        expect(fatTop, closeTo(proteinTop, 1.0));

        if (size.width == 1024) {
          final bananaRect = tester.getRect(bananaCard);
          final customRect = tester.getRect(
            find.byKey(Key('food_result_${tallerCustom.id}')),
          );
          expect(customRect.top, closeTo(bananaRect.top, 0.5));
          expect(customRect.height, closeTo(bananaRect.height, 0.5));
          expect(customRect.bottom, closeTo(bananaRect.bottom, 0.5));
        }
        expect(tester.takeException(), isNull);
      }

      // Narrowest viewport at 2.0x text scale in dark mode stays overflow-free.
      tester.view.physicalSize = const Size(320, 568);
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            key: const ValueKey('responsive_320_scaled'),
            theme: AppTheme.dark,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(2.0)),
              child: child!,
            ),
            home: Scaffold(body: NutritionPage(repository: repository)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('nutrition_section_foods')));
      await tester.pumpAndSettle();
      final scrollable = find
          .descendant(
            of: find.byType(ListView).last,
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.byKey(Key('food_result_${tallerCustom.id}')),
        240,
        scrollable: scrollable,
      );
      expect(find.text('Spiced roasted chickpeas with herbs'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'search keyboard submit runs immediately, cancels pending debounce, guards stale responses, and works after clearing',
    (tester) async {
      final repository = _ControlledSearchFoodRepository();
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: NutritionPage(repository: repository),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('nutrition_section_foods')));
      await tester.pumpAndSettle();

      final search = find.byType(TextField);

      // 1. Ordinary text entry still uses the 250 ms debounce.
      await tester.enterText(search, 'banana');
      await tester.pump(const Duration(milliseconds: 100));
      expect(repository.queries, isNot(contains('banana')));
      await tester.pump(const Duration(milliseconds: 200));
      expect(repository.queries.where((q) => q == 'banana'), hasLength(1));
      repository.complete('banana');
      await tester.pumpAndSettle();
      expect(find.text('Banana'), findsOneWidget);

      // 2. Submitting Search runs immediately without waiting for debounce.
      await tester.enterText(search, 'mango');
      await tester.pump(const Duration(milliseconds: 50));
      expect(repository.queries, isNot(contains('mango')));
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      expect(repository.queries.where((q) => q == 'mango'), hasLength(1));

      // 3. Pending debounce was canceled and causes no duplicate request.
      await tester.pump(const Duration(milliseconds: 350));
      expect(repository.queries.where((q) => q == 'mango'), hasLength(1));

      // 4. Submitting a newer query prevents the older pending response from overwriting it.
      await tester.enterText(search, 'apple');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      expect(repository.queries.where((q) => q == 'apple'), hasLength(1));

      repository.complete('apple');
      await tester.pumpAndSettle();
      expect(find.text('Apple'), findsOneWidget);

      repository.complete('mango');
      await tester.pumpAndSettle();
      expect(find.text('Apple'), findsOneWidget);
      expect(find.text('Mango'), findsNothing);

      // 5. Search still works cleanly after clearing and entering another query.
      await tester.tap(find.byTooltip('Clear search'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.text('Banana'), findsOneWidget);

      await tester.enterText(search, 'kela');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      expect(repository.queries.where((q) => q == 'kela'), hasLength(1));
      repository.complete('kela');
      await tester.pumpAndSettle();
      expect(find.text('Banana'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'food library uses category-agnostic built-in messaging while keeping Fruits filter',
    (tester) async {
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: NutritionPage(
              repository: _FoodListRepository([
                builtInFoodCatalog.first,
              ], customUnavailable: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('nutrition_section_foods')));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Browse the offline food catalog and your custom foods. Reference values are shown per 100 g.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('offline fruit catalog'), findsNothing);
      expect(
        find.text(
          'Built-in foods remain available while custom foods cannot be loaded. Retry after checking your connection and sign-in.',
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining('Fruit entries remain available'),
        findsNothing,
      );
      expect(find.widgetWithText(ChoiceChip, 'Fruits'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'food library header backdrop provides horizontal inset without shifting page gutter alignment',
    (tester) async {
      final repository = _LibraryCustomRepository();
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      for (final size in const [
        Size(320, 568),
        Size(360, 780),
        Size(390, 844),
        Size(600, 800),
        Size(720, 800),
      ]) {
        tester.view.physicalSize = size;
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              key: ValueKey('header_backdrop_${size.width.toInt()}'),
              theme: size.width == 320 ? AppTheme.dark : AppTheme.light,
              home: Scaffold(body: NutritionPage(repository: repository)),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('nutrition_section_foods')));
        await tester.pumpAndSettle();

        final expectedGutter = size.width < 600 ? AppSpacing.md : AppSpacing.lg;
        final expectedInset = expectedGutter / 2;
        final headingRect = tester.getRect(find.text('Food Library'));
        final backdropRect = tester.getRect(
          find.byKey(const Key('food_library_header_motion_backdrop')),
        );
        final searchRect = tester.getRect(find.byType(TextField));

        expect(
          headingRect.left,
          closeTo(expectedGutter, 0.5),
          reason: 'width=${size.width}',
        );
        expect(
          backdropRect.left,
          closeTo(headingRect.left - expectedInset, 0.5),
          reason: 'width=${size.width}',
        );
        expect(
          backdropRect.right,
          closeTo(searchRect.right + expectedInset, 0.5),
          reason: 'width=${size.width}',
        );
        expect(backdropRect.left, greaterThanOrEqualTo(0));
        expect(backdropRect.right, lessThanOrEqualTo(size.width));
        expect(tester.takeException(), isNull);
      }

      tester.view.physicalSize = const Size(320, 568);
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            key: const ValueKey('header_backdrop_320_scaled'),
            theme: AppTheme.dark,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(1.8)),
              child: child!,
            ),
            home: Scaffold(body: NutritionPage(repository: repository)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('nutrition_section_foods')));
      await tester.pumpAndSettle();
      final scaledHeading = tester.getRect(find.text('Food Library'));
      final scaledBackdrop = tester.getRect(
        find.byKey(const Key('food_library_header_motion_backdrop')),
      );
      expect(scaledBackdrop.left, closeTo(scaledHeading.left - 8, 0.5));
      expect(scaledBackdrop.left, greaterThanOrEqualTo(0));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'custom food deletion shows specific failure messages, handles thrown errors, replaces snackbars, and allows retry',
    (tester) async {
      final repository = _LibraryCustomRepository();
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(body: NutritionPage(repository: repository)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('nutrition_section_foods')));
      await tester.pumpAndSettle();

      Future<void> attemptDelete() async {
        await tester.tap(find.byTooltip('Custom food actions'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
        await tester.pumpAndSettle();
      }

      const cases = <(CustomFoodFailureKind, String)>[
        (
          CustomFoodFailureKind.conflict,
          'This food changed elsewhere. Refresh before deleting it.',
        ),
        (CustomFoodFailureKind.notFound, 'This custom food no longer exists.'),
        (
          CustomFoodFailureKind.permissionDenied,
          'You do not have access to this custom food.',
        ),
        (
          CustomFoodFailureKind.ownershipMismatch,
          'You do not have access to this custom food.',
        ),
        (
          CustomFoodFailureKind.unauthenticated,
          'Sign in to manage custom foods.',
        ),
        (
          CustomFoodFailureKind.invalidData,
          'This custom food could not be deleted. Refresh and try again.',
        ),
        (
          CustomFoodFailureKind.unavailable,
          'Food could not be deleted. Refresh and try again.',
        ),
        (
          CustomFoodFailureKind.unexpected,
          'Food could not be deleted. Refresh and try again.',
        ),
      ];

      String? previousMessage;
      for (final (kind, expectedMessage) in cases) {
        repository.nextDeleteResult = CustomFoodFailure(kind);
        repository.nextDeleteError = null;
        await attemptDelete();
        expect(find.text(expectedMessage), findsOneWidget);
        if (previousMessage != null && previousMessage != expectedMessage) {
          expect(find.text(previousMessage), findsNothing);
        }
        expect(find.text('Custom sample'), findsOneWidget);
        previousMessage = expectedMessage;
      }

      // Unexpected thrown exceptions show safe fallback copy without internal details.
      repository.nextDeleteResult = null;
      repository.nextDeleteError = StateError('internal-secret-token');
      await attemptDelete();
      expect(
        find.text('Food could not be deleted. Refresh and try again.'),
        findsOneWidget,
      );
      expect(find.textContaining('internal-secret-token'), findsNothing);
      expect(find.text('Custom sample'), findsOneWidget);

      // Retry succeeds and replaces the failure snackbar.
      repository.nextDeleteError = null;
      repository.nextDeleteResult = null;
      await attemptDelete();
      expect(find.text('Custom food deleted.'), findsOneWidget);
      expect(
        find.text('Food could not be deleted. Refresh and try again.'),
        findsNothing,
      );
      expect(find.text('Custom sample'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}

class _FoodListRepository implements FoodRepository {
  _FoodListRepository(this.foods, {this.customUnavailable = false});
  final List<FoodItem> foods;
  final bool customUnavailable;

  @override
  Future<FoodPage> browse({
    String query = '',
    FoodSourceView sourceView = FoodSourceView.allFoods,
    int offset = 0,
    int limit = 30,
  }) async {
    final normalized = query.trim().toLowerCase();
    final matches = foods.where(
      (food) =>
          normalized.isEmpty ||
          food.englishName.toLowerCase().contains(normalized),
    );
    final all = matches.toList();
    final page = offset >= all.length
        ? <FoodItem>[]
        : all.skip(offset).take(limit).toList();
    return FoodPage(
      foods: page,
      totalCount: all.length,
      offset: offset,
      customUnavailable: customUnavailable,
    );
  }

  @override
  Future<FoodItem?> getById(String id) async =>
      foods.where((food) => food.id == id).firstOrNull;
}

class _LibraryCustomRepository extends _FoodListRepository
    implements CustomFoodRepository {
  _LibraryCustomRepository() : super([]) {
    foods.add(_customFood());
  }

  static const _owner = '123e4567-e89b-42d3-a456-426614174000';
  int deleteCalls = 0;
  int browseCalls = 0;
  Completer<CustomFoodResult<void>>? pendingDelete;
  CustomFoodResult<void>? nextDeleteResult;
  Object? nextDeleteError;

  @override
  String? get authenticatedUserId => _owner;

  @override
  bool canManage(FoodItem food) =>
      !food.isBuiltIn && food.ownerUserId == _owner;

  @override
  Future<FoodPage> browse({
    String query = '',
    FoodSourceView sourceView = FoodSourceView.allFoods,
    int offset = 0,
    int limit = 30,
  }) async {
    browseCalls++;
    final all =
        sourceView == FoodSourceView.customFoods ||
            sourceView == FoodSourceView.allFoods
        ? foods.toList()
        : <FoodItem>[];
    final normalized = query.trim().toLowerCase();
    final matches = all
        .where(
          (food) =>
              normalized.isEmpty ||
              food.englishName.toLowerCase().contains(normalized),
        )
        .toList();
    final page = offset >= matches.length
        ? <FoodItem>[]
        : matches.skip(offset).take(limit).toList();
    return FoodPage(foods: page, totalCount: matches.length, offset: offset);
  }

  @override
  Future<CustomFoodResult<List<FoodItem>>> searchCustom({
    String query = '',
  }) async => CustomFoodSuccess(foods);

  @override
  Future<FoodItem?> getById(String id) async =>
      foods.where((food) => food.id == id).firstOrNull;

  @override
  Future<CustomFoodResult<FoodItem?>> getCustomById(String id) async =>
      CustomFoodSuccess(foods.where((food) => food.id == id).firstOrNull);

  @override
  Future<CustomFoodResult<FoodItem>> createCustom(
    CustomFoodDraft draft,
  ) async => CustomFoodFailure(CustomFoodFailureKind.unavailable);

  @override
  Future<CustomFoodResult<FoodItem>> updateCustom(
    FoodItem food,
    CustomFoodDraft draft, {
    DateTime? expectedUpdatedAt,
  }) async => CustomFoodFailure(CustomFoodFailureKind.unavailable);

  @override
  Future<CustomFoodResult<void>> deleteCustom(
    String id, {
    DateTime? expectedUpdatedAt,
  }) async {
    deleteCalls++;
    if (nextDeleteError != null) {
      throw nextDeleteError!;
    }
    if (nextDeleteResult != null) {
      return nextDeleteResult!;
    }
    if (pendingDelete != null) {
      final result = await pendingDelete!.future;
      if (result is CustomFoodSuccess<void>) {
        foods.removeWhere((food) => food.id == id);
      }
      return result;
    }
    foods.removeWhere((food) => food.id == id);
    return const CustomFoodSuccess(null);
  }

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

FoodItem _customFood({
  String id = '123e4567-e89b-42d3-a456-426614174000',
  String name = 'Custom sample',
  String ownerUserId = _LibraryCustomRepository._owner,
}) {
  final now = DateTime.utc(2026, 12, 18);
  return FoodItem(
    id: id,
    englishName: name,
    category: FoodCategory.ingredients,
    description: 'A user-entered food.',
    nutrition: FoodNutrition(
      caloriesKcal: 100,
      proteinG: 5,
      carbohydratesG: 10,
      fatG: 2,
    ),
    servings: const [],
    isBuiltIn: false,
    ownerUserId: ownerUserId,
    aliases: const [],
    provenance: FoodProvenance(
      sourceName: 'User provided',
      sourceReference: 'Custom food entry',
      quality: FoodDataQuality.userProvided,
      notes: 'Not independently verified.',
    ),
    createdAt: now,
    updatedAt: now,
  );
}

class _RefreshableFoodRepository implements FoodRepository {
  final BuiltInFoodRepository _builtIn = const BuiltInFoodRepository();
  bool failBrowse = false;

  @override
  Future<FoodPage> browse({
    String query = '',
    FoodSourceView sourceView = FoodSourceView.allFoods,
    int offset = 0,
    int limit = 30,
  }) {
    if (failBrowse) throw StateError('network unavailable');
    return _builtIn.browse(
      query: query,
      sourceView: sourceView,
      offset: offset,
      limit: limit,
    );
  }

  @override
  Future<FoodItem?> getById(String id) => _builtIn.getById(id);
}

class _ControlledSearchFoodRepository implements FoodRepository {
  final BuiltInFoodRepository _builtIn = const BuiltInFoodRepository();
  final Map<String, Completer<FoodPage>> pending = {};
  final List<String> queries = [];

  void complete(String query) {
    pending[query]!.complete(
      _builtIn.browse(query: query, sourceView: FoodSourceView.fruits),
    );
  }

  @override
  Future<FoodPage> browse({
    String query = '',
    FoodSourceView sourceView = FoodSourceView.allFoods,
    int offset = 0,
    int limit = 30,
  }) {
    if (query.trim().isEmpty) {
      return _builtIn.browse(
        query: query,
        sourceView: sourceView,
        offset: offset,
        limit: limit,
      );
    }
    final normalized = query.trim();
    queries.add(normalized);
    return pending.putIfAbsent(normalized, Completer<FoodPage>.new).future;
  }

  @override
  Future<FoodItem?> getById(String id) => _builtIn.getById(id);
}

FoodItem _namedFood(String id, String name) => FoodItem(
  id: id,
  englishName: name,
  category: FoodCategory.fruits,
  description: 'Reference item for pagination and lifecycle tests.',
  nutrition: FoodNutrition(
    caloriesKcal: 80,
    proteinG: 1,
    carbohydratesG: 20,
    fatG: 0.2,
  ),
  servings: const [],
  isBuiltIn: true,
  aliases: const [],
  provenance: FoodProvenance(
    sourceName: 'Test catalog',
    sourceReference: 'Fixture',
    quality: FoodDataQuality.reference,
    notes: 'Test data only.',
  ),
);

class _ControlledPaginationRepository implements FoodRepository {
  final List<FoodItem> foods = List.generate(
    35,
    (index) => _namedFood('food-$index', 'Fruit $index'),
  );
  Completer<FoodPage>? staleLoadMore;

  @override
  Future<FoodPage> browse({
    String query = '',
    FoodSourceView sourceView = FoodSourceView.allFoods,
    int offset = 0,
    int limit = 30,
  }) {
    if (sourceView == FoodSourceView.allFoods && offset > 0) {
      staleLoadMore = Completer<FoodPage>();
      return staleLoadMore!.future;
    }
    return Future.value(
      FoodPage(
        foods: foods.skip(offset).take(limit).toList(),
        totalCount: foods.length,
        offset: offset,
      ),
    );
  }

  @override
  Future<FoodItem?> getById(String id) async =>
      foods.where((food) => food.id == id).firstOrNull;
}

class _DuplicatePageRepository implements FoodRepository {
  final List<FoodItem> foods = List.generate(
    31,
    (index) => _namedFood('food-$index', 'Fruit $index'),
  );

  @override
  Future<FoodPage> browse({
    String query = '',
    FoodSourceView sourceView = FoodSourceView.allFoods,
    int offset = 0,
    int limit = 30,
  }) async {
    if (offset == 0) {
      return FoodPage(
        foods: foods.take(30).toList(),
        totalCount: 32,
        offset: 0,
      );
    }
    return FoodPage(
      foods: [foods[29], foods[30]],
      totalCount: 32,
      offset: offset,
    );
  }

  @override
  Future<FoodItem?> getById(String id) async =>
      foods.where((food) => food.id == id).firstOrNull;
}

class _DelayedFoodRepository implements FoodRepository {
  final Completer<FoodPage> completer = Completer<FoodPage>();

  @override
  Future<FoodPage> browse({
    String query = '',
    FoodSourceView sourceView = FoodSourceView.allFoods,
    int offset = 0,
    int limit = 30,
  }) => completer.future;

  @override
  Future<FoodItem?> getById(String id) async => null;
}

Widget _reducedMotionApp(Widget app) => FitTrackMotionScope(
  config: const FitTrackMotionConfig(reducedMotion: true),
  child: app,
);

Future<void> _pumpSettleSafe(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump();
}
