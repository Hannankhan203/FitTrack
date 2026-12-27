import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/features/nutrition/data/custom_food_catalog_repository.dart';
import 'package:fittrack/features/nutrition/data/custom_food_gateway.dart';
import 'package:fittrack/features/nutrition/data/meal_gateway.dart';
import 'package:fittrack/features/nutrition/data/supabase_custom_food_repository.dart';
import 'package:fittrack/features/nutrition/data/supabase_meal_repository.dart';
import 'package:fittrack/features/nutrition/data/unavailable_food_repository.dart';
import 'package:fittrack/features/nutrition/domain/custom_food_repository.dart';
import 'package:fittrack/features/nutrition/domain/food_category.dart';
import 'package:fittrack/features/nutrition/domain/food_item.dart';
import 'package:fittrack/features/nutrition/domain/food_nutrition.dart';
import 'package:fittrack/features/nutrition/domain/food_provenance.dart';
import 'package:fittrack/features/nutrition/domain/food_repository.dart';
import 'package:fittrack/features/nutrition/domain/food_serving.dart';
import 'package:fittrack/features/nutrition/domain/meal_entry.dart';
import 'package:fittrack/features/nutrition/domain/meal_repository.dart';

const owner = '123e4567-e89b-42d3-a456-426614174000';
const otherOwner = '123e4567-e89b-42d3-a456-426614174001';
const sampleFoodId = '123e4567-e89b-42d3-a456-426614174010';
const sampleMealId = '123e4567-e89b-42d3-a456-426614174020';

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

  test('custom catalog repository exposes only authenticated owner custom foods and delegates CRUD', () async {
    final gateway = _CustomGateway()..authenticatedUserIdValue = owner;
    final custom = SupabaseCustomFoodRepository(gateway);
    final catalog = CustomFoodCatalogRepository(custom);

    expect(catalog.authenticatedUserId, owner);
    final emptyPage = await catalog.browse();
    expect(emptyPage.foods, isEmpty);
    expect(emptyPage.totalCount, 0);
    expect(emptyPage.hasMore, isFalse);

    final created = await catalog.createCustom(
      _draft(name: 'Homemade protein mix', aliases: ['my mix']),
    );
    final food = (created as CustomFoodSuccess<FoodItem>).value;
    expect(catalog.canManage(food), isTrue);

    final byAlias = await catalog.browse(query: 'my mix');
    expect(byAlias.foods.single.id, food.id);
    expect(await catalog.getById(food.id), isNotNull);
    expect(
      await catalog.getById('123e4567-e89b-42d3-a456-426614174099'),
      isNull,
    );

    final updated = await catalog.updateCustom(
      food,
      _draft(name: 'Updated protein mix', aliases: ['updated mix']),
      expectedUpdatedAt: food.updatedAt,
    );
    final updatedFood = (updated as CustomFoodSuccess<FoodItem>).value;
    expect(updatedFood.englishName, 'Updated protein mix');

    gateway.authenticatedUserIdValue = otherOwner;
    expect(catalog.canManage(updatedFood), isFalse);
    expect((await catalog.browse()).foods, isEmpty);
    expect(await catalog.getById(updatedFood.id), isNull);

    gateway.authenticatedUserIdValue = owner;
    expect(
      await catalog.deleteCustom(
        updatedFood.id,
        expectedUpdatedAt: updatedFood.updatedAt,
      ),
      isA<CustomFoodSuccess<void>>(),
    );
    expect((await catalog.browse()).foods, isEmpty);
  });

  test('custom catalog repository paginates beyond 100 foods deterministically and deduplicates IDs', () async {
    final gateway = _CustomGateway()..authenticatedUserIdValue = owner;
    final customRepo = SupabaseCustomFoodRepository(gateway);
    for (var i = 0; i < 125; i++) {
      await customRepo.createCustom(
        _draft(name: 'Custom Food ${i.toString().padLeft(3, '0')}'),
      );
    }
    final catalog = CustomFoodCatalogRepository(customRepo);

    final collected = <FoodItem>[];
    for (final offset in [0, 30, 60, 90, 120]) {
      final page = await catalog.browse(offset: offset, limit: 30);
      expect(page.totalCount, 125);
      expect(page.hasMore, offset + page.foods.length < 125);
      collected.addAll(page.foods);
    }
    expect(collected, hasLength(125));
    expect(collected.map((food) => food.id).toSet(), hasLength(125));
    final expectedSortedIds = ([...collected]..sort(compareFoodItems))
        .map((food) => food.id)
        .toList();
    expect(collected.map((food) => food.id).toList(), expectedSortedIds);

    expect(() => catalog.browse(offset: -1), throwsArgumentError);
    expect(() => catalog.browse(limit: 0), throwsArgumentError);
    expect(() => catalog.browse(limit: 101), throwsArgumentError);

    final duplicateItem = _customFoodFixture(name: 'Duplicate Alpha');
    final trailingItem = _customFoodFixture(
      id: '123e4567-e89b-42d3-a456-426614174011',
      name: 'Trailing Beta',
    );
    final dedupCatalog = CustomFoodCatalogRepository(
      _StubCustomFoodRepository(
        onSearch: (_) => CustomFoodSuccess([
          trailingItem,
          duplicateItem,
          duplicateItem,
        ]),
      ),
    );
    final dedupPage = await dedupCatalog.browse();
    expect(dedupPage.totalCount, 2);
    expect(dedupPage.foods.map((food) => food.id), [
      duplicateItem.id,
      trailingItem.id,
    ]);
  });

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

  test('custom catalog repository maps failures distinctly from empty results and missing foods', () async {
    final gateway = _CustomGateway()..authenticatedUserIdValue = owner;
    final catalog = CustomFoodCatalogRepository(
      SupabaseCustomFoodRepository(gateway),
    );
    expect((await catalog.browse()).foods, isEmpty);
    expect(
      await catalog.getById('123e4567-e89b-42d3-a456-426614174099'),
      isNull,
    );

    final failureMappings = {
      CustomFoodFailureKind.unauthenticated:
          FoodLookupFailureKind.unauthenticated,
      CustomFoodFailureKind.permissionDenied:
          FoodLookupFailureKind.permissionDenied,
      CustomFoodFailureKind.ownershipMismatch:
          FoodLookupFailureKind.permissionDenied,
      CustomFoodFailureKind.unavailable: FoodLookupFailureKind.unavailable,
      CustomFoodFailureKind.invalidData: FoodLookupFailureKind.unavailable,
      CustomFoodFailureKind.unexpected: FoodLookupFailureKind.unavailable,
    };

    for (final entry in failureMappings.entries) {
      final failingCatalog = CustomFoodCatalogRepository(
        _StubCustomFoodRepository(
          onSearch: (_) => CustomFoodFailure<List<FoodItem>>(entry.key),
          onGetById: (_) => CustomFoodFailure<FoodItem?>(entry.key),
        ),
      );
      await expectLater(
        failingCatalog.browse(),
        throwsA(
          isA<FoodLookupException>().having(
            (error) => error.kind,
            'kind',
            entry.value,
          ),
        ),
      );
      await expectLater(
        failingCatalog.getById(sampleFoodId),
        throwsA(
          isA<FoodLookupException>().having(
            (error) => error.kind,
            'kind',
            entry.value,
          ),
        ),
      );
    }
  });

  test('unavailable food repository rejects CRUD capability and reports serviceUnavailable', () async {
    const repository = UnavailableFoodRepository();
    expect(repository is CustomFoodRepository, isFalse);

    await expectLater(repository.browse(offset: -1), throwsArgumentError);
    await expectLater(repository.browse(limit: 0), throwsArgumentError);
    await expectLater(repository.browse(limit: 101), throwsArgumentError);

    await expectLater(
      repository.browse(),
      throwsA(
        isA<FoodLookupException>().having(
          (error) => error.kind,
          'kind',
          FoodLookupFailureKind.serviceUnavailable,
        ),
      ),
    );
    await expectLater(
      repository.getById(sampleFoodId),
      throwsA(
        isA<FoodLookupException>().having(
          (error) => error.kind,
          'kind',
          FoodLookupFailureKind.serviceUnavailable,
        ),
      ),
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
      final food = _customFoodFixture();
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

  test('historical meal entries preserve legacy slug IDs and snapshots when food lookup returns null', () async {
    final gateway = _CustomGateway()..authenticatedUserIdValue = owner;
    final catalog = CustomFoodCatalogRepository(
      SupabaseCustomFoodRepository(gateway),
    );
    final timestamp = DateTime.utc(2026, 12, 9).toIso8601String();

    for (final legacySlug in ['apple', 'banana', 'mango']) {
      final entry = MealEntry.fromJson({
        'id': sampleMealId,
        'owner_user_id': owner,
        'food_id': legacySlug,
        'food_name_snapshot': 'Historical $legacySlug',
        'meal_type': MealType.breakfast.id,
        'calendar_date': '2026-12-09',
        'quantity_grams': 100,
        'calories_kcal': 80,
        'protein_g': 1,
        'carbohydrates_g': 20,
        'fat_g': 0.2,
        'fiber_g': 2,
        'sugar_g': 10,
        'saturated_fat_g': null,
        'created_at': timestamp,
        'updated_at': timestamp,
      });
      expect(await catalog.getById(legacySlug), isNull);
      final draft = MealEntryDraft.fromExistingSnapshot(
        existing: entry,
        mealType: MealType.lunch,
        calendarDate: DateTime(2026, 12, 9),
        quantityGrams: 150,
      );
      expect(draft.foodId, legacySlug);
      expect(draft.foodName, 'Historical $legacySlug');
      expect(draft.nutrition.caloriesKcal, closeTo(120, 0.001));
    }
  });

  test('meal repository derives owner, stores snapshots, lists by day, updates and deletes', () async {
    final gateway = _MealGateway()..authenticatedUserIdValue = owner;
    final repository = SupabaseMealRepository(gateway);
    final food = _customFoodFixture(name: 'Custom Banana');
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
    expect(entry.foodName, 'Custom Banana');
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
      food: _customFoodFixture(),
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
    final food = _customFoodFixture(name: 'Case Check Meal Food');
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

FoodItem _customFoodFixture({
  String id = sampleFoodId,
  String name = 'Sample Custom Food',
  String ownerUserId = owner,
  FoodCategory category = FoodCategory.fruits,
  List<String> aliases = const ['sample'],
  FoodNutrition? nutrition,
  List<FoodServing>? servings,
}) {
  final timestamp = DateTime.utc(2026, 12, 9);
  return FoodItem(
    id: id,
    englishName: name,
    category: category,
    description: 'User-entered food fixture.',
    nutrition:
        nutrition ??
        FoodNutrition(
          caloriesKcal: 89,
          proteinG: 1.1,
          carbohydratesG: 22.8,
          fatG: 0.3,
          fiberG: 2.6,
          sugarG: 12.2,
        ),
    servings:
        servings ??
        [FoodServing(id: 'serving', label: '1 serving', weightGrams: 118)],
    isBuiltIn: false,
    ownerUserId: ownerUserId,
    aliases: aliases,
    provenance: FoodProvenance(
      sourceName: 'User entry',
      sourceReference: 'custom-food:$id',
      quality: FoodDataQuality.userProvided,
      notes: 'Synthetic test fixture.',
    ),
    createdAt: timestamp,
    updatedAt: timestamp,
  );
}

class _CustomGateway implements CustomFoodGateway {
  String? authenticatedUserIdValue;
  final List<CustomFoodRow> rows = [];
  int counter = 0;
  int selectPageCalls = 0;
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

class _StubCustomFoodRepository implements CustomFoodRepository {
  _StubCustomFoodRepository({this.onSearch, this.onGetById});

  final CustomFoodResult<List<FoodItem>> Function(String query)? onSearch;
  final CustomFoodResult<FoodItem?> Function(String id)? onGetById;

  @override
  String? get authenticatedUserId => owner;

  @override
  bool canManage(FoodItem food) => food.ownerUserId == owner;

  @override
  Future<CustomFoodResult<List<FoodItem>>> searchCustom({
    String query = '',
  }) async => onSearch?.call(query) ?? const CustomFoodSuccess(<FoodItem>[]);

  @override
  Future<CustomFoodResult<FoodItem?>> getCustomById(String id) async =>
      onGetById?.call(id) ?? const CustomFoodSuccess<FoodItem?>(null);

  @override
  Future<CustomFoodResult<FoodItem>> createCustom(CustomFoodDraft draft) async =>
      const CustomFoodFailure<FoodItem>(CustomFoodFailureKind.unavailable);

  @override
  Future<CustomFoodResult<FoodItem>> updateCustom(
    FoodItem food,
    CustomFoodDraft draft, {
    DateTime? expectedUpdatedAt,
  }) async =>
      const CustomFoodFailure<FoodItem>(CustomFoodFailureKind.unavailable);

  @override
  Future<CustomFoodResult<void>> deleteCustom(
    String id, {
    DateTime? expectedUpdatedAt,
  }) async => const CustomFoodFailure<void>(CustomFoodFailureKind.unavailable);
}
