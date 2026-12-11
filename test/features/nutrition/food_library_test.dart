import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/nutrition/data/pakistani_food_catalog.dart';
import 'package:fittrack/features/nutrition/domain/food_category.dart';
import 'package:fittrack/features/nutrition/domain/food_item.dart';
import 'package:fittrack/features/nutrition/domain/food_page.dart';
import 'package:fittrack/features/nutrition/domain/food_repository.dart';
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
    await tester.enterText(find.byType(TextField), 'biryani');
    await tester.pumpAndSettle();
    expect(find.text('Chicken biryani'), findsOneWidget);

    repository.failBrowse = true;
    refreshVersion.value++;
    await tester.pumpAndSettle();

    expect(find.text('Chicken biryani'), findsOneWidget);
    expect(find.text('Could not refresh foods'), findsOneWidget);
    expect(find.textContaining('previously loaded list'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'search, category filtering, details and serving calculation work offline',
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
      expect(find.text('Food Library'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'biryani');
      await tester.pumpAndSettle();
      expect(find.text('Chicken biryani'), findsOneWidget);
      await tester.tap(find.text('Chicken biryani'));
      await tester.pumpAndSettle();
      expect(find.byType(FoodDetailPage), findsOneWidget);
      expect(
        find.text(
          'Values are calculated from the canonical per 100 g reference.',
        ),
        findsOneWidget,
      );
      expect(find.text('160.2 kcal'), findsOneWidget);
      await tester.tap(find.text('150 g'));
      await tester.pumpAndSettle();
      expect(find.text('240.3 kcal'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Chicken biryani'), findsOneWidget);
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
        home: NutritionPage(repository: const BuiltInFoodRepository()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Foods'));
    await tester.pumpAndSettle();
    expect(find.text('Food Library'), findsOneWidget);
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
    FoodCategory? category,
    int offset = 0,
    int limit = 30,
  }) {
    if (failBrowse) throw StateError('network unavailable');
    return _builtIn.browse(
      query: query,
      category: category,
      offset: offset,
      limit: limit,
    );
  }

  @override
  Future<FoodItem?> getById(String id) => _builtIn.getById(id);
}
