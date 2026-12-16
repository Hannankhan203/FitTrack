import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/nutrition/data/pakistani_food_catalog.dart';
import 'package:fittrack/features/nutrition/domain/food_item.dart';
import 'package:fittrack/features/nutrition/domain/food_page.dart';
import 'package:fittrack/features/nutrition/domain/food_repository.dart';
import 'package:fittrack/features/nutrition/domain/food_source_view.dart';
import 'package:fittrack/features/nutrition/presentation/food_detail_page.dart';
import 'package:fittrack/features/nutrition/presentation/nutrition_page.dart';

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
        builder: (context, version, _) => MaterialApp(
          theme: AppTheme.light,
          home: NutritionPage(repository: repository, refreshVersion: version),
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
        MaterialApp(
          theme: AppTheme.light,
          home: NutritionPage(repository: const BuiltInFoodRepository()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Foods'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
      expect(find.text('Food Library'), findsOneWidget);
      for (final source in ['All Foods', 'Fruits', 'Custom Foods']) {
        expect(find.widgetWithText(ChoiceChip, source), findsOneWidget);
      }
      expect(find.text('All categories'), findsNothing);
      expect(find.text('Breads'), findsNothing);
      expect(find.text('Rice & grains'), findsNothing);
      await tester.enterText(find.byType(TextField), 'banana');
      await tester.pumpAndSettle();
      expect(find.text('Banana'), findsOneWidget);
      await tester.tap(find.text('Banana'));
      await tester.pumpAndSettle();
      expect(find.byType(FoodDetailPage), findsOneWidget);
      expect(
        find.text(
          'Values are calculated from the canonical per 100 g reference.',
        ),
        findsOneWidget,
      );
      expect(find.text('89.0 kcal'), findsOneWidget);
      await tester.tap(find.text('150 g'));
      await tester.pumpAndSettle();
      expect(find.text('133.5 kcal'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Banana'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('missing food id renders a useful not-found state', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: FoodDetailPage(
          foodId: 'missing-id',
          repository: const BuiltInFoodRepository(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Food not found'), findsOneWidget);
  });

  testWidgets(
    'Nutrition title follows the FitTrack header hierarchy and stays separate',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            appBar: AppBar(title: const Text('FitTrack')),
            body: NutritionPage(repository: const BuiltInFoodRepository()),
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

      await tester.tap(find.widgetWithText(ChoiceChip, 'Foods'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
      await tester.drag(
        find.byType(ListView).hitTestable().first,
        const Offset(0, -500),
      );
      await tester.pumpAndSettle();
      expect(find.text('FitTrack'), findsOneWidget);
      expect(find.text('Nutrition'), findsOneWidget);
      expect(find.byType(AppBar), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'library restores source and query after returning from details',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: NutritionPage(repository: const BuiltInFoodRepository()),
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
      MaterialApp(
        theme: AppTheme.light,
        home: NutritionPage(repository: repository),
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
      MaterialApp(
        theme: AppTheme.dark,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: NutritionPage(repository: const BuiltInFoodRepository()),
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
    return pending.putIfAbsent(query.trim(), Completer<FoodPage>.new).future;
  }

  @override
  Future<FoodItem?> getById(String id) => _builtIn.getById(id);
}
