import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/nutrition/data/pakistani_food_catalog.dart';
import 'package:fittrack/features/nutrition/presentation/food_detail_page.dart';
import 'package:fittrack/features/nutrition/presentation/nutrition_page.dart';

void main() {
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
