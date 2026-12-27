import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/features/nutrition/data/combined_food_repository.dart';
import 'package:fittrack/features/nutrition/data/custom_food_gateway.dart';
import 'package:fittrack/features/nutrition/data/built_in_food_catalog.dart';
import 'package:fittrack/features/nutrition/data/supabase_custom_food_repository.dart';
import 'package:fittrack/features/nutrition/data/meal_gateway.dart';
import 'package:fittrack/features/nutrition/data/supabase_meal_repository.dart';
import 'package:fittrack/features/nutrition/domain/custom_food_repository.dart';
import 'package:fittrack/features/nutrition/domain/food_category.dart';
import 'package:fittrack/features/nutrition/domain/food_item.dart';
import 'package:fittrack/features/nutrition/domain/food_page.dart';
import 'package:fittrack/features/nutrition/domain/food_repository.dart';
import 'package:fittrack/features/nutrition/domain/food_provenance.dart';
import 'package:fittrack/features/nutrition/domain/food_serving.dart';
import 'package:fittrack/features/nutrition/domain/food_source_view.dart';
import 'package:fittrack/features/nutrition/domain/meal_entry.dart';
import 'package:fittrack/features/nutrition/domain/meal_repository.dart';

const owner = '123e4567-e89b-42d3-a456-426614174000';
const otherOwner = '123e4567-e89b-42d3-a456-426614174001';

void main() {
  test('custom drafts require core nutrients and preserve nullable optional values', () {
    expect(
      () => CustomFoodDraft(
        name: 'Food',
        category: FoodCategory.ingredients,
        caloriesKcal: null,
        proteinG: 1,
        carbohydratesG: 2,
        fatG: 1,
      ),
      throwsA(isA<Exception>()),
    );
    final draft = _draft();
    expect(draft.caloriesKcal, 100);
    expect(draft.fiberG, isNull);
    expect(draft.servings.single.weightGrams, 120);
  });

  test('custom food writes use authenticated owner, user-provided provenance, and UUIDs', () async {
    final gateway = _CustomGateway()..authenticatedUserIdValue = owner;
    final repository = SupabaseCustomFoodRepository(gateway);
    final created = await repository.createCustom(_draft());
    expect(created, isA<CustomFoodSuccess<FoodItem>>());
    final food = (created as CustomFoodSuccess<FoodItem>).value;
    expect(food.ownerUserId, owner);
    expect(food.id, matches(RegExp(r'^[0-9a-f-]{36}$')));
    expect(food.provenance.quality.name, 'userProvided');
    expect(gateway.rows.single['owner_user_id'], owner);
    expect(gateway.rows.single['data_quality'], 'userProvided');
    final persisted = gateway.rows.single;
    expect(persisted['food_id'], food.id);
    expect(persisted, containsPair('category', 'ingredients'));
    expect(persisted, isNot(contains('id')));
    expect(persisted, isNot(contains('food_category')));
    expect(persisted['aliases'], ['homemade']);
    expect(persisted['servings'], [
      {'id': 'cup', 'label': '1 cup', 'weight_grams': 120.0},
    ]);
    expect(persisted['calories_kcal'], 100.0);
    expect(persisted['protein_g'], 5.0);
    expect(persisted['fiber_g'], isNull);
    final reloaded = await repository.searchCustom();
    final decoded =
        (reloaded as CustomFoodSuccess<List<FoodItem>>).value.single;
    expect(decoded.id, food.id);
    expect(decoded.aliases, ['homemade']);
    expect(decoded.servings.single.weightGrams, 120);
    expect(decoded.nutrition?.caloriesKcal, 100);
  });

  test('custom foods can be edited and deleted only by their owner', () async {
    final gateway = _CustomGateway()..authenticatedUserIdValue = owner;
    final repo = SupabaseCustomFoodRepository(gateway);
    final created =
        (await repo.createCustom(_draft())) as CustomFoodSuccess<FoodItem>;
    final result = await repo.searchCustom(query: 'homemade');
    expect(
      (result as CustomFoodSuccess<List<FoodItem>>).value.single.id,
      created.value.id,
    );
    expect(repo.canManage(created.value), isTrue);
    final edited = await repo.updateCustom(
      created.value,
      _draft(name: 'Updated food'),
      expectedUpdatedAt: created.value.updatedAt,
    );
    expect(
      (edited as CustomFoodSuccess<FoodItem>).value.englishName,
      'Updated food',
    );
    gateway.authenticatedUserIdValue = otherOwner;
    expect(repo.canManage(edited.value), isFalse);
    expect(
      await repo.updateCustom(edited.value, _draft()),
      isA<CustomFoodFailure<FoodItem>>(),
    );
    expect(
      await repo.deleteCustom(edited.value.id),
      isA<CustomFoodFailure<void>>(),
    );
    gateway.authenticatedUserIdValue = owner;
    expect(
      await repo.deleteCustom(
        edited.value.id,
        expectedUpdatedAt: edited.value.updatedAt,
      ),
      isA<CustomFoodSuccess<void>>(),
    );
    expect(gateway.rows, isEmpty);
  });

  test('custom search matches English, local names, and aliases', () async {
    final gateway = _CustomGateway()..authenticatedUserIdValue = owner;
    final repository = SupabaseCustomFoodRepository(gateway);
    await repository.createCustom(
      _draft(name: 'Lentils', localName: 'دال', aliases: ['daal']),
    );
    for (final query in ['lent', 'دال', 'daal']) {
      final result = await repository.searchCustom(query: query);
      expect((result as CustomFoodSuccess<List<FoodItem>>).value, hasLength(1));
    }
  });

  test('deleting custom food leaves recorded meal snapshot intact', () async {
    final customGateway = _CustomGateway()..authenticatedUserIdValue = owner;
    final customRepository = SupabaseCustomFoodRepository(customGateway);
    final created = (await customRepository.createCustom(
      _draft(name: 'Saved custom food'),
    )) as CustomFoodSuccess<FoodItem>;
    final mealGateway = _MealGateway()..authenticatedUserIdValue = owner;
    final meals = SupabaseMealRepository(mealGateway);
    final date = DateTime.now();
    final added = await meals.add(
      MealEntryDraft(
        food: created.value,
        mealType: MealType.lunch,
        calendarDate: date,
        quantityGrams: 100,
      ),
    );
    final snapshot = (added as MealRepositorySuccess<MealEntry>).value;
    await customRepository.deleteCustom(created.value.id);
    final history = await meals.listForDate(date);
    final retained =
        (history as MealRepositorySuccess<List<MealEntry>>).value.single;
    expect(retained.foodId, snapshot.foodId);
    expect(retained.foodName, 'Saved custom food');
    expect(retained.nutrition.caloriesKcal, snapshot.nutrition.caloriesKcal);
  });

  test(
    'custom food stale updates return conflict and preserve newer row',
    () async {
      final gateway = _CustomGateway()..authenticatedUserIdValue = owner;
      final repo = SupabaseCustomFoodRepository(gateway);
      final created =
          (await repo.createCustom(_draft())) as CustomFoodSuccess<FoodItem>;
      final saved = (await repo.updateCustom(
        created.value,
        _draft(name: 'Latest'),
      )) as CustomFoodSuccess<FoodItem>;
      final stale = await repo.updateCustom(
        created.value,
        _draft(name: 'Stale overwrite'),
        expectedUpdatedAt: created.value.updatedAt,
      );
      expect(
        (stale as CustomFoodFailure<FoodItem>).kind,
        CustomFoodFailureKind.conflict,
      );
      expect(gateway.rows.single['english_name'], saved.value.englishName);
    },
  );

  test('combined repository searches custom aliases with offline built-ins and cannot manage built-ins', () async {
    final gateway = _CustomGateway()..authenticatedUserIdValue = owner;
    final custom = SupabaseCustomFoodRepository(gateway);
    await custom.createCustom(
      _draft(name: 'Homemade protein mix', aliases: ['my mix']),
    );
    final combined = CombinedFoodRepository(
      builtIn: const BuiltInFoodRepository(),
      custom: custom,
    );
    final results = await combined.browse(query: 'my mix');
    expect(results.foods.single.englishName, 'Homemade protein mix');
    final matchesFruit = await combined.browse(query: 'banana');
    expect(matchesFruit.foods.any((f) => f.id == 'banana'), isTrue);
    expect(combined.canManage(builtInFoodCatalog.first), isFalse);
    expect(await combined.getById('banana'), isNotNull);
  });

  test(
    'source views keep built-in fruits separate from custom categories',
    () async {
      final gateway = _CustomGateway()..authenticatedUserIdValue = owner;
      final repo = SupabaseCustomFoodRepository(gateway);
      await repo.createCustom(
        _draft(name: 'Custom banana', category: FoodCategory.fruits),
      );
      await repo.createCustom(
        _draft(name: 'Custom lentils', category: FoodCategory.legumes),
      );
      final combined = CombinedFoodRepository(
        builtIn: const BuiltInFoodRepository(),
        custom: repo,
      );
      final fruits = await combined.browse(sourceView: FoodSourceView.fruits);
      expect(fruits.foods.map((food) => food.id), ['apple', 'banana', 'mango']);
      final custom = await combined.browse(
        sourceView: FoodSourceView.customFoods,
      );
      expect(custom.foods.map((food) => food.englishName), [
        'Custom banana',
        'Custom lentils',
      ]);
      expect((await combined.browse()).foods, hasLength(5));
    },
  );

  test('custom results beyond 100 are retrieved once and cached', () async {
    final gateway = _CustomGateway()..authenticatedUserIdValue = owner;
    final repo = SupabaseCustomFoodRepository(gateway);
    for (var i = 0; i < 105; i++) {
      await repo.createCustom(
        _draft(name: 'Food ${i.toString().padLeft(3, '0')}'),
      );
    }
    final result = await repo.searchCustom();
    final foods = (result as CustomFoodSuccess<List<FoodItem>>).value;
    expect(foods, hasLength(105));
    expect(foods.map((food) => food.id).toSet(), hasLength(105));
    expect(gateway.selectPageCalls, 2);
    await repo.searchCustom(query: 'Food 10');
    expect(gateway.selectPageCalls, 2);
  });

  test('missing custom food and custom lookup failure are distinct', () async {
    final gateway = _CustomGateway()..authenticatedUserIdValue = owner;
    final combined = CombinedFoodRepository(
      builtIn: const BuiltInFoodRepository(),
      custom: SupabaseCustomFoodRepository(gateway),
    );
    expect(
      await combined.getById('123e4567-e89b-42d3-a456-426614174099'),
      isNull,
    );
    final failedGateway = _CustomGateway()
      ..authenticatedUserIdValue = owner
      ..failReads = true;
    final unavailable = CombinedFoodRepository(
      builtIn: const BuiltInFoodRepository(),
      custom: SupabaseCustomFoodRepository(failedGateway),
    );
    await expectLater(
      unavailable.getById('123e4567-e89b-42d3-a456-426614174099'),
      throwsA(isA<FoodLookupException>()),
    );
  });

  test('searchCustom reports ownershipMismatch when account switches mid-load or on gateway error', () async {
    final switchedGateway = _CustomGateway()
      ..authenticatedUserIdValue = owner
      ..switchUserOnSelect = otherOwner;
    final switchedRepo = SupabaseCustomFoodRepository(switchedGateway);
    final midLoadResult = await switchedRepo.searchCustom();
    expect(
      midLoadResult,
      isA<CustomFoodFailure<List<FoodItem>>>().having(
        (failure) => failure.kind,
        'kind',
        CustomFoodFailureKind.ownershipMismatch,
      ),
    );

    final errorGateway = _CustomGateway()
      ..authenticatedUserIdValue = owner
      ..switchUserOnSelect = otherOwner
      ..failWith = const CustomFoodGatewayException(
        CustomFoodFailureKind.permissionDenied,
      );
    final errorRepo = SupabaseCustomFoodRepository(errorGateway);
    final errorResult = await errorRepo.searchCustom();
    expect(
      errorResult,
      isA<CustomFoodFailure<List<FoodItem>>>().having(
        (failure) => failure.kind,
        'kind',
        CustomFoodFailureKind.ownershipMismatch,
      ),
    );
  });

  test(
    'custom food decode rejects non-string provenance fields cleanly',
    () async {
      final gateway = _CustomGateway()..authenticatedUserIdValue = owner;
      final repo = SupabaseCustomFoodRepository(gateway);
      await repo.createCustom(_draft(name: 'Malformed provenance food'));
      gateway.rows.single['source_name'] = null;
      final freshRepo = SupabaseCustomFoodRepository(gateway);
      final result = await freshRepo.searchCustom();
      expect(result, isA<CustomFoodFailure<List<FoodItem>>>());
      expect(
        (result as CustomFoodFailure<List<FoodItem>>).kind,
        CustomFoodFailureKind.invalidData,
      );
    },
  );

  test(
    'meal draft calculates a quantity-specific immutable nutrient snapshot',
    () {
      final food = builtInFoodCatalog.firstWhere((item) => item.id == 'banana');
      final draft = MealEntryDraft(
        food: food,
        mealType: MealType.lunch,
        calendarDate: DateTime(2026, 12, 9, 22),
        quantityGrams: 50,
      );
      expect(draft.nutrition.caloriesKcal, closeTo(44.5, 0.001));
      expect(draft.nutrition.proteinG, closeTo(0.55, 0.001));
      expect(draft.calendarDate.day, 9);
      final unavailableFood = FoodItem(
        id: 'unavailable-food',
        englishName: 'Unavailable food',
        category: FoodCategory.fruits,
        description: 'Nutrition is not reported.',
        nutrition: null,
        servings: const [],
        isBuiltIn: true,
        aliases: const [],
        provenance: FoodProvenance(
          sourceName: 'Unknown',
          sourceReference: 'Unknown',
          quality: FoodDataQuality.unavailable,
          notes: 'No values supplied.',
        ),
      );
      expect(
        () => MealEntryDraft(
          food: unavailableFood,
          mealType: MealType.dinner,
          calendarDate: DateTime.now(),
          quantityGrams: 100,
        ),
        throwsA(isA<Exception>()),
      );
      expect(
        () => MealEntryDraft(
          food: food,
          mealType: MealType.breakfast,
          calendarDate: DateTime.now().add(const Duration(days: 1)),
          quantityGrams: 100,
        ),
        throwsA(isA<Exception>()),
      );
    },
  );

  test('meal repository derives owner, stores snapshots, lists by day, updates and deletes', () async {
    final gateway = _MealGateway()..authenticatedUserIdValue = owner;
    final repository = SupabaseMealRepository(gateway);
    final food = builtInFoodCatalog.firstWhere((item) => item.id == 'banana');
    final draft = MealEntryDraft(
      food: food,
      mealType: MealType.breakfast,
      calendarDate: DateTime(2026, 12, 9),
      quantityGrams: 100,
    );
    final result = await repository.add(draft);
    expect(result, isA<MealRepositorySuccess<MealEntry>>());
    final entry = (result as MealRepositorySuccess<MealEntry>).value;
    expect(entry.ownerUserId, owner);
    expect(entry.nutrition.caloriesKcal, 89);
    expect(entry.foodName, 'Banana');
    expect(gateway.rows.single['owner_user_id'], owner);
    expect(gateway.rows.single['calendar_date'], '2026-12-09');
    expect(
      (await repository.listForDate(
        DateTime(2026, 12, 9),
        mealType: MealType.breakfast,
      )),
      isA<MealRepositorySuccess<List<MealEntry>>>(),
    );
    final updated = await repository.update(
      entry.id,
      MealEntryDraft(
        food: food,
        mealType: MealType.dinner,
        calendarDate: DateTime(2026, 12, 9),
        quantityGrams: 50,
      ),
      expectedUpdatedAt: entry.updatedAt,
    );
    final saved = (updated as MealRepositorySuccess<MealEntry>).value;
    expect(saved.mealType, MealType.dinner);
    expect(
      await repository.delete(entry.id, expectedUpdatedAt: saved.updatedAt),
      isA<MealRepositorySuccess<void>>(),
    );
    expect(gateway.rows, isEmpty);
  });

  test('meal repository rejects unavailable auth, invalid values, and session changes', () async {
    final gateway = _MealGateway();
    final repository = SupabaseMealRepository(gateway);
    final valid = MealEntryDraft(
      food: builtInFoodCatalog.first,
      mealType: MealType.snacks,
      calendarDate: DateTime.now(),
      quantityGrams: 100,
    );
    expect(
      (await repository.add(valid) as MealRepositoryFailure).kind,
      MealRepositoryFailureKind.unauthenticated,
    );
    gateway.authenticatedUserIdValue = owner;
    gateway.changeUserOnNextWrite = true;
    expect(
      (await repository.add(valid) as MealRepositoryFailure).kind,
      MealRepositoryFailureKind.ownershipMismatch,
    );
  });

  test('custom food and meal repositories accept mixed-case owner UUIDs and map Errors and malformed rows cleanly', () async {
    final customGateway = _CustomGateway()..authenticatedUserIdValue = owner;
    final customRepo = SupabaseCustomFoodRepository(customGateway);
    await customRepo.createCustom(_draft(name: 'Case Check Food'));

    customGateway.authenticatedUserIdValue = owner.toUpperCase();
    final mixedSearch = await customRepo.searchCustom();
    expect(mixedSearch, isA<CustomFoodSuccess<List<FoodItem>>>());
    final mixedFood =
        (mixedSearch as CustomFoodSuccess<List<FoodItem>>).value.single;
    expect(customRepo.canManage(mixedFood), isTrue);

    final malformedCustomGateway = _CustomGateway()
      ..authenticatedUserIdValue = owner
      ..rows.add({...customGateway.rows.single, 'servings': 'not-a-list'});
    final malformedCustomResult = await SupabaseCustomFoodRepository(
      malformedCustomGateway,
    ).searchCustom();
    expect(
      (malformedCustomResult as CustomFoodFailure<List<FoodItem>>).kind,
      CustomFoodFailureKind.invalidData,
    );

    customGateway.failWith = StateError('custom error');
    final customErrorResult = await customRepo.createCustom(_draft());
    expect(
      (customErrorResult as CustomFoodFailure<FoodItem>).kind,
      CustomFoodFailureKind.unexpected,
    );

    final mealGateway = _MealGateway()..authenticatedUserIdValue = owner;
    final mealRepo = SupabaseMealRepository(mealGateway);
    final food = builtInFoodCatalog.firstWhere((item) => item.id == 'banana');
    final date = DateTime(2026, 12, 9);
    await mealRepo.add(
      MealEntryDraft(
        food: food,
        mealType: MealType.breakfast,
        calendarDate: date,
        quantityGrams: 100,
      ),
    );

    mealGateway.authenticatedUserIdValue = owner.toUpperCase();
    final mixedMeals = await mealRepo.listForDate(date);
    expect(mixedMeals, isA<MealRepositorySuccess<List<MealEntry>>>());
    expect(
      (mixedMeals as MealRepositorySuccess<List<MealEntry>>).value,
      hasLength(1),
    );

    mealGateway.rows.single['calories_kcal'] = 'not-a-number';
    final malformedMeal = await mealRepo.listForDate(date);
    expect(
      (malformedMeal as MealRepositoryFailure<List<MealEntry>>).kind,
      MealRepositoryFailureKind.invalidData,
    );

    mealGateway.failWith = StateError('meal error');
    final mealErrorResult = await mealRepo.add(
      MealEntryDraft(
        food: food,
        mealType: MealType.lunch,
        calendarDate: date,
        quantityGrams: 100,
      ),
    );
    expect(
      (mealErrorResult as MealRepositoryFailure<MealEntry>).kind,
      MealRepositoryFailureKind.unexpected,
    );
  });

  test('combined repository retrieves all built-in pages beyond 100 without truncating or duplicating', () async {
    final builtInItems = List<FoodItem>.generate(
      125,
      (i) => _builtInItem(
        id: 'built-in-${i.toString().padLeft(3, '0')}',
        name: 'Built-in Food ${i.toString().padLeft(3, '0')}',
      ),
    );
    final builtIn = _PagedBuiltInFoodRepository(builtInItems);
    final gateway = _CustomGateway()..authenticatedUserIdValue = owner;
    final customRepo = SupabaseCustomFoodRepository(gateway);
    await customRepo.createCustom(_draft(name: 'Custom Alpha'));
    await customRepo.createCustom(_draft(name: 'Custom Zeta'));
    final countingCustom = _CountingCustomFoodRepository(customRepo);
    final combined = CombinedFoodRepository(
      builtIn: builtIn,
      custom: countingCustom,
    );

    final firstPage = await combined.browse(offset: 0, limit: 30);
    expect(firstPage.totalCount, 127);
    expect(firstPage.foods, hasLength(30));
    expect(firstPage.hasMore, isTrue);
    expect(builtIn.browseOffsets, [0, 100]);
    expect(builtIn.browseLimits, [100, 100]);
    expect(countingCustom.searchCustomCalls, 1);

    final collected = <FoodItem>[...firstPage.foods];
    for (final offset in [30, 60, 90, 120]) {
      final page = await combined.browse(offset: offset, limit: 30);
      expect(page.totalCount, 127);
      collected.addAll(page.foods);
    }
    expect(collected, hasLength(127));
    expect(collected.map((food) => food.id).toSet(), hasLength(127));
    expect(collected.any((food) => food.id == 'built-in-124'), isTrue);
    final expectedSortedIds = ([
      ...collected,
    ]..sort(compareFoodItems)).map((food) => food.id).toList();
    expect(collected.map((food) => food.id).toList(), expectedSortedIds);
    expect(countingCustom.searchCustomCalls, 5);

    final deepMatch = await combined.browse(query: 'Built-in Food 120');
    expect(deepMatch.totalCount, 1);
    expect(deepMatch.foods.single.id, 'built-in-120');
    expect(countingCustom.searchCustomCalls, 6);

    final builtInCallsBeforeFruits = builtIn.browseOffsets.length;
    final customCallsBeforeFruits = countingCustom.searchCustomCalls;
    final fruits = await combined.browse(
      sourceView: FoodSourceView.fruits,
      offset: 100,
      limit: 30,
    );
    expect(fruits.totalCount, 125);
    expect(fruits.foods, hasLength(25));
    expect(fruits.foods.every((food) => food.isBuiltIn), isTrue);
    expect(builtIn.browseOffsets.length - builtInCallsBeforeFruits, 2);
    expect(countingCustom.searchCustomCalls, customCallsBeforeFruits);

    final builtInCallsBeforeCustom = builtIn.browseOffsets.length;
    final customCallsBeforeCustom = countingCustom.searchCustomCalls;
    final customOnly = await combined.browse(
      sourceView: FoodSourceView.customFoods,
    );
    expect(customOnly.totalCount, 2);
    expect(customOnly.foods.map((food) => food.englishName), [
      'Custom Alpha',
      'Custom Zeta',
    ]);
    expect(builtIn.browseOffsets.length, builtInCallsBeforeCustom);
    expect(countingCustom.searchCustomCalls, customCallsBeforeCustom + 1);
  });

  test('combined repository terminates safely on empty, non-advancing, or overlapping built-in pages', () async {
    final gateway = _CustomGateway()..authenticatedUserIdValue = owner;
    final customRepo = SupabaseCustomFoodRepository(gateway);

    final emptyWithMore = _StubBuiltInFoodRepository(
      (offset, limit) =>
          FoodPage(foods: const [], totalCount: 250, offset: offset),
    );
    final emptyCombined = CombinedFoodRepository(
      builtIn: emptyWithMore,
      custom: customRepo,
    );
    final emptyPage = await emptyCombined.browse();
    expect(emptyPage.foods, isEmpty);
    expect(emptyPage.totalCount, 0);
    expect(emptyWithMore.calls, 1);

    final repeatedItems = List<FoodItem>.generate(
      50,
      (i) => _builtInItem(
        id: 'repeat-${i.toString().padLeft(3, '0')}',
        name: 'Repeat Food ${i.toString().padLeft(3, '0')}',
      ),
    );
    final nonAdvancing = _StubBuiltInFoodRepository(
      (offset, limit) =>
          FoodPage(foods: repeatedItems, totalCount: 150, offset: 0),
    );
    final nonAdvancingCombined = CombinedFoodRepository(
      builtIn: nonAdvancing,
      custom: customRepo,
    );
    final nonAdvancingPage = await nonAdvancingCombined.browse(limit: 100);
    expect(nonAdvancingPage.totalCount, 50);
    expect(nonAdvancingPage.foods, hasLength(50));
    expect(nonAdvancing.calls, 2);

    final sharedItem = _builtInItem(id: 'shared-item', name: 'Shared Food');
    final trailingItem = _builtInItem(
      id: 'trailing-item',
      name: 'Trailing Food',
    );
    final overlapping = _StubBuiltInFoodRepository(
      (offset, limit) => offset == 0
          ? FoodPage(foods: [sharedItem], totalCount: 2, offset: 0)
          : FoodPage(
              foods: [sharedItem, trailingItem],
              totalCount: 3,
              offset: offset,
            ),
    );
    final overlappingCombined = CombinedFoodRepository(
      builtIn: overlapping,
      custom: customRepo,
    );
    final overlappingPage = await overlappingCombined.browse();
    expect(overlappingPage.totalCount, 2);
    expect(overlappingPage.foods.map((food) => food.id), [
      'shared-item',
      'trailing-item',
    ]);
    expect(overlapping.calls, 2);
  });
}

CustomFoodDraft _draft({
  String name = 'Test food',
  String? localName,
  List<String> aliases = const ['homemade'],
  FoodCategory category = FoodCategory.ingredients,
}) => CustomFoodDraft(
  name: name,
  localName: localName,
  category: category,
  caloriesKcal: 100,
  proteinG: 5,
  carbohydratesG: 12,
  fatG: 2,
  aliases: aliases,
  servings: [FoodServing(id: 'cup', label: '1 cup', weightGrams: 120)],
);

class _CustomGateway implements CustomFoodGateway {
  String? authenticatedUserIdValue;
  final List<CustomFoodRow> rows = [];
  int counter = 0;
  int selectPageCalls = 0;
  bool failReads = false;
  Object? failWith;
  String? switchUserOnSelect;
  @override
  String? get authenticatedUserId => authenticatedUserIdValue;
  @override
  Future<List<CustomFoodRow>> selectOwnedPage(
    String ownerId, {
    required int offset,
    required int limit,
  }) async {
    selectPageCalls++;
    if (switchUserOnSelect case final nextOwner?) {
      authenticatedUserIdValue = nextOwner;
    }
    if (failWith case final error?) throw error;
    if (failReads) throw Exception('test read failure');
    final owned =
        rows
            .where(
              (r) =>
                  (r['owner_user_id'] as String?)?.toLowerCase() ==
                  ownerId.toLowerCase(),
            )
            .toList()
          ..sort((a, b) {
            final byName = (a['english_name'] as String).compareTo(
              b['english_name'] as String,
            );
            return byName == 0
                ? (a['food_id'] as String).compareTo(b['food_id'] as String)
                : byName;
          });
    return owned.skip(offset).take(limit).toList();
  }

  @override
  Future<CustomFoodRow> insertOwned(
    String ownerId,
    CustomFoodRow values,
  ) async {
    if (failWith case final error?) throw error;
    final now = DateTime.now().toUtc().toIso8601String();
    final row = {
      ...values,
      'owner_user_id': ownerId,
      'is_built_in': false,
      'food_id':
          '123e4567-e89b-42d3-a456-${(++counter).toString().padLeft(12, '0')}',
      'created_at': now,
      'updated_at': now,
    };
    rows.add(row);
    return row;
  }

  @override
  Future<CustomFoodRow?> updateOwned(
    String ownerId,
    String id,
    CustomFoodRow values, {
    DateTime? expectedUpdatedAt,
  }) async {
    final i = rows.indexWhere(
      (r) => r['owner_user_id'] == ownerId && r['food_id'] == id,
    );
    if (i < 0) return null;
    if (expectedUpdatedAt != null &&
        DateTime.parse(rows[i]['updated_at'] as String) != expectedUpdatedAt) {
      return null;
    }
    rows[i] = {
      ...rows[i],
      ...values,
      'updated_at': DateTime.now()
          .toUtc()
          .add(const Duration(seconds: 1))
          .toIso8601String(),
    };
    return rows[i];
  }

  @override
  Future<bool> deleteOwned(
    String ownerId,
    String id, {
    DateTime? expectedUpdatedAt,
  }) async {
    final row = rows
        .where((r) => r['owner_user_id'] == ownerId && r['food_id'] == id)
        .firstOrNull;
    if (row == null ||
        (expectedUpdatedAt != null &&
            DateTime.parse(row['updated_at'] as String) != expectedUpdatedAt)) {
      return false;
    }
    final before = rows.length;
    rows.removeWhere(
      (r) => r['owner_user_id'] == ownerId && r['food_id'] == id,
    );
    return rows.length < before;
  }
}

class _MealGateway implements MealGateway {
  String? authenticatedUserIdValue;
  bool changeUserOnNextWrite = false;
  Object? failWith;
  final List<MealDataRow> rows = [];
  @override
  String? get authenticatedUserId => authenticatedUserIdValue;
  @override
  Future<MealDataRow> insert(String ownerId, MealDataRow values) async {
    if (failWith case final error?) throw error;
    rows.add(values);
    if (changeUserOnNextWrite) authenticatedUserIdValue = otherOwner;
    return values;
  }

  @override
  Future<List<MealDataRow>> selectDate(
    String ownerId,
    String date, {
    String? mealType,
    required int limit,
  }) async {
    if (failWith case final error?) throw error;
    return rows
        .where(
          (r) =>
              (r['owner_user_id'] as String?)?.toLowerCase() ==
                  ownerId.toLowerCase() &&
              r['calendar_date'] == date &&
              (mealType == null || r['meal_type'] == mealType),
        )
        .take(limit)
        .toList();
  }

  @override
  Future<List<MealDataRow>> selectHistory(
    String ownerId, {
    required String from,
    required String through,
    String? mealType,
    String? beforeDate,
    String? beforeCreatedAt,
    String? beforeId,
    required int limit,
  }) async => rows.take(limit).toList();
  @override
  Future<MealDataRow?> update(
    String ownerId,
    String id,
    MealDataRow values, {
    DateTime? expectedUpdatedAt,
  }) async {
    final i = rows.indexWhere(
      (r) => r['owner_user_id'] == ownerId && r['id'] == id,
    );
    if (i < 0) return null;
    rows[i] = {...rows[i], ...values};
    return rows[i];
  }

  @override
  Future<bool> delete(
    String ownerId,
    String id, {
    DateTime? expectedUpdatedAt,
  }) async {
    final count = rows.length;
    rows.removeWhere((r) => r['owner_user_id'] == ownerId && r['id'] == id);
    return rows.length < count;
  }
}

FoodItem _builtInItem({required String id, required String name}) {
  final sample = builtInFoodCatalog.first;
  return FoodItem(
    id: id,
    englishName: name,
    category: FoodCategory.fruits,
    description: sample.description,
    nutrition: sample.nutrition,
    servings: sample.servings,
    isBuiltIn: true,
    aliases: const [],
    provenance: sample.provenance,
  );
}

class _PagedBuiltInFoodRepository implements FoodRepository {
  _PagedBuiltInFoodRepository(this._items);
  final List<FoodItem> _items;
  final List<int> browseOffsets = [];
  final List<int> browseLimits = [];

  @override
  Future<FoodPage> browse({
    String query = '',
    FoodSourceView sourceView = FoodSourceView.allFoods,
    int offset = 0,
    int limit = 30,
  }) async {
    browseOffsets.add(offset);
    browseLimits.add(limit);
    if (offset < 0 || limit < 1 || limit > 100) {
      throw ArgumentError('Invalid food page bounds.');
    }
    if (sourceView == FoodSourceView.customFoods) {
      return FoodPage(foods: const [], totalCount: 0, offset: offset);
    }
    final term = query.trim().toLowerCase();
    final matches = _items.where((food) {
      return term.isEmpty ||
          [
            food.englishName,
            food.localName ?? '',
            ...food.aliases,
          ].any((value) => value.toLowerCase().contains(term));
    }).toList()..sort(compareFoodItems);
    final page = offset >= matches.length
        ? <FoodItem>[]
        : matches.skip(offset).take(limit).toList();
    return FoodPage(foods: page, totalCount: matches.length, offset: offset);
  }

  @override
  Future<FoodItem?> getById(String id) async {
    for (final food in _items) {
      if (food.id == id) return food;
    }
    return null;
  }
}

class _StubBuiltInFoodRepository implements FoodRepository {
  _StubBuiltInFoodRepository(this._onBrowse);
  final FoodPage Function(int offset, int limit) _onBrowse;
  int calls = 0;

  @override
  Future<FoodPage> browse({
    String query = '',
    FoodSourceView sourceView = FoodSourceView.allFoods,
    int offset = 0,
    int limit = 30,
  }) async {
    calls++;
    return _onBrowse(offset, limit);
  }

  @override
  Future<FoodItem?> getById(String id) async => null;
}

class _CountingCustomFoodRepository implements CustomFoodRepository {
  _CountingCustomFoodRepository(this._delegate);
  final CustomFoodRepository _delegate;
  int searchCustomCalls = 0;

  @override
  String? get authenticatedUserId => _delegate.authenticatedUserId;
  @override
  bool canManage(FoodItem food) => _delegate.canManage(food);
  @override
  Future<CustomFoodResult<List<FoodItem>>> searchCustom({String query = ''}) {
    searchCustomCalls++;
    return _delegate.searchCustom(query: query);
  }

  @override
  Future<CustomFoodResult<FoodItem?>> getCustomById(String id) =>
      _delegate.getCustomById(id);
  @override
  Future<CustomFoodResult<FoodItem>> createCustom(CustomFoodDraft draft) =>
      _delegate.createCustom(draft);
  @override
  Future<CustomFoodResult<FoodItem>> updateCustom(
    FoodItem food,
    CustomFoodDraft draft, {
    DateTime? expectedUpdatedAt,
  }) =>
      _delegate.updateCustom(food, draft, expectedUpdatedAt: expectedUpdatedAt);
  @override
  Future<CustomFoodResult<void>> deleteCustom(
    String id, {
    DateTime? expectedUpdatedAt,
  }) => _delegate.deleteCustom(id, expectedUpdatedAt: expectedUpdatedAt);
}
