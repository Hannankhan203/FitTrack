import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/features/nutrition/data/combined_food_repository.dart';
import 'package:fittrack/features/nutrition/data/custom_food_gateway.dart';
import 'package:fittrack/features/nutrition/data/pakistani_food_catalog.dart';
import 'package:fittrack/features/nutrition/data/supabase_custom_food_repository.dart';
import 'package:fittrack/features/nutrition/data/meal_gateway.dart';
import 'package:fittrack/features/nutrition/data/supabase_meal_repository.dart';
import 'package:fittrack/features/nutrition/domain/custom_food_repository.dart';
import 'package:fittrack/features/nutrition/domain/food_category.dart';
import 'package:fittrack/features/nutrition/domain/food_item.dart';
import 'package:fittrack/features/nutrition/domain/food_serving.dart';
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
    final result = await repo.searchCustom(
      query: 'homemade',
      category: FoodCategory.ingredients,
    );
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
    final matchesBoth = await combined.browse(query: 'naan');
    expect(matchesBoth.foods.any((f) => f.id == 'naan-plain'), isTrue);
    expect(combined.canManage(pakistaniFoodCatalog.first), isFalse);
    expect(await combined.getById('roti-chapati'), isNotNull);
  });

  test(
    'meal draft calculates a quantity-specific immutable nutrient snapshot',
    () {
      final food = pakistaniFoodCatalog.firstWhere(
        (item) => item.id == 'roti-chapati',
      );
      final draft = MealEntryDraft(
        food: food,
        mealType: MealType.lunch,
        calendarDate: DateTime(2026, 12, 9, 22),
        quantityGrams: 50,
      );
      expect(draft.nutrition.caloriesKcal, closeTo(141, 0.001));
      expect(draft.nutrition.proteinG, closeTo(4.85, 0.001));
      expect(draft.calendarDate.day, 9);
      expect(
        () => MealEntryDraft(
          food: pakistaniFoodCatalog.firstWhere(
            (item) => item.id == 'chicken-tikka',
          ),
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
    final food = pakistaniFoodCatalog.firstWhere(
      (item) => item.id == 'roti-chapati',
    );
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
    expect(entry.nutrition.caloriesKcal, 282);
    expect(entry.foodName, 'Roti / Chapati');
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
      food: pakistaniFoodCatalog.first,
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
}

CustomFoodDraft _draft({
  String name = 'Test food',
  List<String> aliases = const ['homemade'],
}) => CustomFoodDraft(
  name: name,
  category: FoodCategory.ingredients,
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
  @override
  String? get authenticatedUserId => authenticatedUserIdValue;
  @override
  Future<List<CustomFoodRow>> selectOwned(String ownerId) async =>
      rows.where((r) => r['owner_user_id'] == ownerId).toList();
  @override
  Future<CustomFoodRow> insertOwned(
    String ownerId,
    CustomFoodRow values,
  ) async {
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
  final List<MealDataRow> rows = [];
  @override
  String? get authenticatedUserId => authenticatedUserIdValue;
  @override
  Future<MealDataRow> insert(String ownerId, MealDataRow values) async {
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
  }) async => rows
      .where(
        (r) =>
            r['owner_user_id'] == ownerId &&
            r['calendar_date'] == date &&
            (mealType == null || r['meal_type'] == mealType),
      )
      .take(limit)
      .toList();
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
