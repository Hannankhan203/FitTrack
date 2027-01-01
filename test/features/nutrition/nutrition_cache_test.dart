import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/storage/owner_scoped_json_cache.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/nutrition/data/local_nutrition_cache.dart';
import 'package:fittrack/features/nutrition/domain/daily_nutrition_summary.dart';
import 'package:fittrack/features/nutrition/domain/food_nutrition.dart';
import 'package:fittrack/features/nutrition/domain/meal_entry.dart';
import 'package:fittrack/features/nutrition/domain/meal_repository.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_goals.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_goals_repository.dart';
import 'package:fittrack/features/nutrition/presentation/daily_nutrition_dashboard_page.dart';
import 'package:fittrack/features/steps/domain/daily_steps_values.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _ownerA = '123e4567-e89b-42d3-a456-426614174000';
const _ownerB = '123e4567-e89b-42d3-a456-426614174001';

class _MemKv implements LocalJsonKeyValueStore {
  final Map<String, String> values = <String, String>{};

  @override
  Future<String?> readString(String key) async => values[key];

  @override
  Future<bool> writeString(String key, String value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    values.remove(key);
    return true;
  }
}

class _FakeMealRepository implements MealRepository {
  _FakeMealRepository(this._owner);

  final String? _owner;
  List<MealEntry> entries = const [];
  MealRepositoryFailureKind? failureKind;
  bool shouldThrow = false;

  @override
  String? get currentUserId => _owner;

  @override
  Future<MealRepositoryResult<List<MealEntry>>> listHistory({
    required DateTime from,
    required DateTime through,
    MealType? mealType,
    MealEntry? before,
    int limit = 30,
  }) async {
    if (shouldThrow) throw StateError('offline');
    if (failureKind != null) return MealRepositoryFailure(failureKind!);
    final day = stepsCalendarDate(from);
    return MealRepositorySuccess(
      entries.where((e) => e.calendarDate == day).toList(),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeNutritionGoalsRepository implements NutritionGoalsRepository {
  _FakeNutritionGoalsRepository(this._owner);

  final String? _owner;
  NutritionGoals? goals;
  NutritionGoalsFailureKind? failureKind;
  bool shouldThrow = false;

  @override
  String? get currentUserId => _owner;

  @override
  Future<NutritionGoalsResult<NutritionGoals?>> loadCurrent() async {
    if (shouldThrow) throw StateError('offline');
    if (failureKind != null) return NutritionGoalsFailure(failureKind!);
    return NutritionGoalsSuccess(goals);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

MealEntry _meal({
  required String id,
  required String owner,
  required DateTime date,
  double calories = 450,
}) {
  final ts = DateTime.utc(date.year, date.month, date.day, 12, 0);
  return MealEntry(
    id: id,
    ownerUserId: owner,
    foodId: 'oats',
    foodName: 'Oats',
    mealType: MealType.breakfast,
    calendarDate: stepsCalendarDate(date),
    quantityGrams: 100,
    nutrition: FoodNutrition(
      caloriesKcal: calories,
      proteinG: 20,
      carbohydratesG: 60,
      fatG: 10,
    ),
    createdAt: ts,
    updatedAt: ts,
  );
}

NutritionGoals _goals(String owner, {double calories = 2000}) {
  final ts = DateTime.utc(2026, 4, 6, 8, 0);
  return NutritionGoals(
    userId: owner,
    dailyCaloriesKcal: calories,
    dailyProteinG: 150,
    dailyCarbohydratesG: null,
    dailyFatG: null,
    createdAt: ts,
    updatedAt: ts,
  );
}

void main() {
  group('LocalNutritionCache & DailyNutritionSummary serialization', () {
    test('enforces exact date key/payload check, owner isolation, and null goals distinction', () async {
      final kv = _MemKv();
      final today = DateTime.utc(2026, 4, 6);
      final yesterday = DateTime.utc(2026, 4, 5);
      final cache = LocalNutritionCache(
        store: kv,
        clock: () => DateTime.utc(2026, 4, 6, 13, 0),
      );

      final summary = DailyNutritionSummary.calculate(today, [
        _meal(
          id: '123e4567-e89b-42d3-a456-426614174401',
          owner: _ownerA,
          date: today,
          calories: 650,
        ),
      ]);
      await cache.writeDailySummary(_ownerA, summary: summary);
      await cache.writeGoals(_ownerA, goals: null);

      final readToday = await cache.readDailySummary(_ownerA, date: today);
      expect(readToday, isNotNull);
      expect(readToday!.value.caloriesKcal, 650);

      final readGoals = await cache.readGoals(_ownerA);
      expect(readGoals, isNotNull);
      expect(readGoals!.value, isNull);

      expect(await cache.readDailySummary(_ownerA, date: yesterday), isNull);
      expect(await cache.readDailySummary(_ownerB, date: today), isNull);
      expect(await cache.readGoals(_ownerB), isNull);

      kv.values[LocalNutritionCache.summaryStorageKeyForOwnerAndDate(
            _ownerA,
            today,
          )!] =
          '{corrupt';
      expect(await cache.readDailySummary(_ownerA, date: today), isNull);
    });
  });

  group('DailyNutritionDashboardPage read-through cache widget tests', () {
    testWidgets(
      'restores cached summary & goals on cold offline launch without leaking across dates or accounts',
      (tester) async {
        final kv = _MemKv();
        final now = DateTime(2026, 4, 6, 15, 0);
        final today = stepsCalendarDate(now);
        final yesterday = today.subtract(const Duration(days: 1));
        var selectedDate = today;

        final mealRepo = _FakeMealRepository(_ownerA)
          ..entries = [
            _meal(
              id: '123e4567-e89b-42d3-a456-426614174402',
              owner: _ownerA,
              date: today,
              calories: 720,
            ),
          ];
        final goalsRepo = _FakeNutritionGoalsRepository(_ownerA)
          ..goals = _goals(_ownerA, calories: 2100);

        Widget buildApp({
          required MealRepository meals,
          required NutritionGoalsRepository goals,
          required DateTime date,
        }) => FitTrackMotionScope(
          config: const FitTrackMotionConfig(reducedMotion: true),
          child: MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: DailyNutritionDashboardPage(
                date: date,
                onDateChanged: (next) => selectedDate = next,
                mealRepository: meals,
                goalsRepository: goals,
                onViewMeals: () {},
                cache: LocalNutritionCache(store: kv, clock: () => now),
                clock: () => now,
              ),
            ),
          ),
        );

        // Online load populates both date summary cache and goals cache.
        await tester.pumpWidget(
          buildApp(meals: mealRepo, goals: goalsRepo, date: today),
        );
        await tester.pumpAndSettle();
        expect(find.text('720 / 2100 kcal'), findsOneWidget);
        expect(
          find.byKey(const Key('daily_nutrition_cached_banner')),
          findsNothing,
        );

        // Cold restart while both repositories fail transiently.
        mealRepo.failureKind = MealRepositoryFailureKind.unavailable;
        goalsRepo.failureKind = NutritionGoalsFailureKind.unavailable;
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();

        await tester.pumpWidget(
          buildApp(meals: mealRepo, goals: goalsRepo, date: today),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('daily_nutrition_cached_banner')),
          findsOneWidget,
        );
        expect(find.text('Showing cached data'), findsOneWidget);
        expect(find.text('720 / 2100 kcal'), findsOneWidget);

        // Uncached yesterday while offline MUST show meal data unavailable, never today's totals.
        await tester.pumpWidget(
          buildApp(meals: mealRepo, goals: goalsRepo, date: yesterday),
        );
        await tester.pumpAndSettle();
        expect(find.text('Meal data is unavailable'), findsOneWidget);
        expect(find.textContaining('720'), findsNothing);

        // Authoritative failure for today MUST NOT use cached summary or goals.
        mealRepo.failureKind = MealRepositoryFailureKind.ownershipMismatch;
        goalsRepo.failureKind = NutritionGoalsFailureKind.ownershipMismatch;
        await tester.pumpWidget(
          buildApp(meals: mealRepo, goals: goalsRepo, date: today),
        );
        await tester.pumpAndSettle();
        expect(find.text('Meal data is unavailable'), findsOneWidget);
        expect(find.text('Daily goals could not be loaded'), findsOneWidget);
        expect(
          find.byKey(const Key('daily_nutrition_cached_banner')),
          findsNothing,
        );

        // Different user offline does not see Owner A's cached nutrition summary.
        final foreignMeals = _FakeMealRepository(_ownerB)
          ..failureKind = MealRepositoryFailureKind.unavailable;
        final foreignGoals = _FakeNutritionGoalsRepository(_ownerB)
          ..failureKind = NutritionGoalsFailureKind.unavailable;
        await tester.pumpWidget(
          buildApp(meals: foreignMeals, goals: foreignGoals, date: today),
        );
        await tester.pumpAndSettle();
        expect(find.text('Meal data is unavailable'), findsOneWidget);
        expect(find.textContaining('720'), findsNothing);
        expect(selectedDate, today);

        // Re-mount Owner A offline from cache, then recover online -> replaces values and clears banner.
        await tester.pumpWidget(
          buildApp(
            meals: mealRepo
              ..failureKind = MealRepositoryFailureKind.unavailable,
            goals: goalsRepo
              ..failureKind = NutritionGoalsFailureKind.unavailable,
            date: today,
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('daily_nutrition_cached_banner')),
          findsOneWidget,
        );

        mealRepo
          ..failureKind = null
          ..entries = [
            _meal(
              id: '123e4567-e89b-42d3-a456-426614174403',
              owner: _ownerA,
              date: today,
              calories: 1150,
            ),
          ];
        goalsRepo
          ..failureKind = null
          ..goals = _goals(_ownerA, calories: 2300);
        await tester.tap(find.byKey(const Key('daily_nutrition_cached_retry')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('daily_nutrition_cached_banner')),
          findsNothing,
        );
        expect(find.text('1150 / 2300 kcal'), findsOneWidget);
      },
    );
  });

  test('LocalNutritionCache degrades gracefully when storage throws', () async {
    final throwingStore = _ThrowingKv();
    final today = DateTime.utc(2026, 4, 6);
    final cache = LocalNutritionCache(
      store: throwingStore,
      clock: () => DateTime.utc(2026, 4, 6, 12),
    );
    await cache.writeDailySummary(
      _ownerA,
      summary: DailyNutritionSummary.calculate(today, const []),
    );
    await cache.writeGoals(_ownerA, goals: null);
    expect(await cache.readDailySummary(_ownerA, date: today), isNull);
    expect(await cache.readGoals(_ownerA), isNull);
  });
}

class _ThrowingKv implements LocalJsonKeyValueStore {
  @override
  Future<String?> readString(String key) =>
      Future.error(StateError('disk error'));

  @override
  Future<bool> writeString(String key, String value) =>
      Future.error(StateError('disk full'));

  @override
  Future<bool> remove(String key) => Future.error(StateError('disk error'));
}
