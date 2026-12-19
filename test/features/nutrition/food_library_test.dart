import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/nutrition/data/pakistani_food_catalog.dart';
import 'package:fittrack/features/nutrition/domain/custom_food_repository.dart';
import 'package:fittrack/features/nutrition/domain/food_item.dart';
import 'package:fittrack/features/nutrition/domain/food_category.dart';
import 'package:fittrack/features/nutrition/domain/food_nutrition.dart';
import 'package:fittrack/features/nutrition/domain/food_page.dart';
import 'package:fittrack/features/nutrition/domain/food_provenance.dart';
import 'package:fittrack/features/nutrition/domain/food_repository.dart';
import 'package:fittrack/features/nutrition/domain/food_source_view.dart';
import 'package:fittrack/features/nutrition/presentation/food_detail_page.dart';
import 'package:fittrack/features/nutrition/presentation/custom_food_form_page.dart';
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
      await tester.tap(find.byKey(const Key('nutrition_section_foods')));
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

      await tester.tap(find.byKey(const Key('nutrition_section_foods')));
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

  testWidgets('food results emphasize energy and label macro units', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: NutritionPage(repository: const BuiltInFoodRepository()),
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
        MaterialApp(
          theme: AppTheme.dark,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.7)),
            child: child!,
          ),
          home: NutritionPage(repository: _FoodListRepository([food])),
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
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(body: NutritionPage(repository: repository)),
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
}

class _FoodListRepository implements FoodRepository {
  _FoodListRepository(this.foods);
  final List<FoodItem> foods;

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
    return FoodPage(foods: page, totalCount: all.length, offset: offset);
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
    foods.removeWhere((food) => food.id == id);
    return const CustomFoodSuccess(null);
  }

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

FoodItem _customFood() {
  final now = DateTime.utc(2026, 12, 18);
  return FoodItem(
    id: '123e4567-e89b-42d3-a456-426614174000',
    englishName: 'Custom sample',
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
    ownerUserId: _LibraryCustomRepository._owner,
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
