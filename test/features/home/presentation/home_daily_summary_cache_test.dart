import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/storage/owner_scoped_json_cache.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/auth/presentation/auth_repository_scope.dart';
import 'package:fittrack/features/cardio/domain/cardio_analytics.dart';
import 'package:fittrack/features/home/data/local_home_daily_summary_cache.dart';
import 'package:fittrack/features/home/domain/home_dashboard.dart';
import 'package:fittrack/features/home/domain/home_dashboard_repository.dart';
import 'package:fittrack/features/home/presentation/home_page.dart';
import 'package:fittrack/features/hydration/domain/hydration_goal.dart';
import 'package:fittrack/features/hydration/domain/hydration_repository.dart';
import 'package:fittrack/features/nutrition/domain/daily_nutrition_summary.dart';
import 'package:fittrack/features/nutrition/domain/food_nutrition.dart';
import 'package:fittrack/features/nutrition/domain/meal_entry.dart';
import 'package:fittrack/features/nutrition/domain/meal_repository.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_goals.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_goals_repository.dart';
import 'package:fittrack/features/profile/domain/fitness_targets.dart';
import 'package:fittrack/features/steps/data/local_step_checkpoint_store.dart';
import 'package:fittrack/features/steps/data/local_step_sync_queue_store.dart';
import 'package:fittrack/features/steps/domain/daily_steps_values.dart';
import 'package:fittrack/features/weight/domain/weight_goal.dart';
import 'package:fittrack/features/weight/domain/weight_record.dart';
import 'package:fittrack/features/weight/domain/weight_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../fakes/fake_auth_repository.dart';

const _ownerA = '123e4567-e89b-42d3-a456-426614174000';
const _ownerB = '123e4567-e89b-42d3-a456-426614174001';

class _MemKv
    implements
        LocalJsonKeyValueStore,
        StepCheckpointKeyValueStore,
        StepSyncQueueKeyValueStore {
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

class _FakeMealRepo implements MealRepository {
  _FakeMealRepo(this._owner, {required this._calories});

  final String? Function() _owner;
  final double Function() _calories;

  @override
  String? get currentUserId => _owner();

  @override
  Future<MealRepositoryResult<List<MealEntry>>> listForDate(
    DateTime date, {
    MealType? mealType,
    int limit = 100,
  }) async {
    final owner = _owner();
    if (owner == null) {
      return const MealRepositoryFailure(
        MealRepositoryFailureKind.unauthenticated,
      );
    }
    final day = stepsCalendarDate(date);
    final ts = DateTime.utc(day.year, day.month, day.day, 12, 0);
    return MealRepositorySuccess([
      MealEntry(
        id: '123e4567-e89b-42d3-a456-426614174410',
        ownerUserId: owner,
        foodId: 'lunch-bowl',
        foodName: 'Lunch Bowl',
        mealType: MealType.lunch,
        calendarDate: day,
        quantityGrams: 100,
        nutrition: FoodNutrition(
          caloriesKcal: _calories(),
          proteinG: 120,
          carbohydratesG: 180,
          fatG: 50,
        ),
        createdAt: ts,
        updatedAt: ts,
      ),
    ]);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeNutritionGoalsRepo implements NutritionGoalsRepository {
  _FakeNutritionGoalsRepo(this._owner);

  final String? Function() _owner;

  @override
  String? get currentUserId => _owner();

  @override
  Future<NutritionGoalsResult<NutritionGoals?>> loadCurrent() async {
    final owner = _owner();
    if (owner == null) {
      return const NutritionGoalsFailure(
        NutritionGoalsFailureKind.unauthenticated,
      );
    }
    final ts = DateTime.utc(2026, 4, 6, 9, 0);
    return NutritionGoalsSuccess(
      NutritionGoals(
        userId: owner,
        dailyCaloriesKcal: 2100,
        dailyProteinG: 140,
        dailyCarbohydratesG: null,
        dailyFatG: null,
        createdAt: ts,
        updatedAt: ts,
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHydrationEntryRepo implements HydrationEntryRepository {
  _FakeHydrationEntryRepo(this._owner, {required this._consumedMl});

  final String? Function() _owner;
  final int Function() _consumedMl;

  @override
  Future<HydrationResult<int>> totalForDate(DateTime date) async {
    if (_owner() == null) {
      return const HydrationFailure(HydrationFailureKind.unauthenticated);
    }
    return HydrationSuccess(_consumedMl());
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHydrationGoalRepo implements HydrationGoalRepository {
  _FakeHydrationGoalRepo(this._owner);

  final String? Function() _owner;

  @override
  Future<HydrationResult<HydrationGoal?>> getCurrent() async {
    final owner = _owner();
    if (owner == null) {
      return const HydrationFailure(HydrationFailureKind.unauthenticated);
    }
    final ts = DateTime.utc(2026, 4, 6, 9, 0);
    return HydrationSuccess(
      HydrationGoal(
        userId: owner,
        targetMl: 2500,
        createdAt: ts,
        updatedAt: ts,
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeWeightRecordRepo implements WeightRecordRepository {
  _FakeWeightRecordRepo(
    this._owner, {
    required this._clock,
    required this._weightKg,
  });

  final String? Function() _owner;
  final DateTime Function() _clock;
  final double Function() _weightKg;

  @override
  Future<WeightResult<WeightRecord?>> getLatest() async {
    final owner = _owner();
    if (owner == null) {
      return const WeightFailure(WeightFailureKind.unauthenticated);
    }
    final day = stepsCalendarDate(_clock());
    final ts = DateTime.utc(day.year, day.month, day.day, 9, 0);
    return WeightSuccess(
      WeightRecord(
        id: '123e4567-e89b-42d3-a456-426614174111',
        ownerUserId: owner,
        weightKg: _weightKg(),
        measuredOn: day,
        createdAt: ts,
        updatedAt: ts,
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeWeightGoalRepo implements WeightGoalRepository {
  _FakeWeightGoalRepo(this._owner, {required this._clock});

  final String? Function() _owner;
  final DateTime Function() _clock;

  @override
  Future<WeightResult<WeightGoal?>> getCurrent() async {
    final owner = _owner();
    if (owner == null) {
      return const WeightFailure(WeightFailureKind.unauthenticated);
    }
    final day = stepsCalendarDate(_clock());
    final ts = DateTime.utc(day.year, day.month, day.day, 9, 0);
    return WeightSuccess(
      WeightGoal(
        id: '123e4567-e89b-42d3-a456-426614174222',
        ownerUserId: owner,
        targetWeightKg: 72.0,
        goalCreatedOn: day,
        createdAt: ts,
        updatedAt: ts,
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _HomeDashboardTestHarness {
  _HomeDashboardTestHarness({
    required String? Function() owner,
    required DateTime Function() clock,
    this.calories = 1650,
    this.hydrationMl = 1800,
    this.weightKg = 74.2,
  }) {
    repository = HomeDashboardRepository(
      currentUserId: owner,
      meals: _FakeMealRepo(owner, calories: () => calories),
      nutritionGoals: _FakeNutritionGoalsRepo(owner),
      hydrationEntries: _FakeHydrationEntryRepo(
        owner,
        consumedMl: () => hydrationMl,
      ),
      hydrationGoals: _FakeHydrationGoalRepo(owner),
      weight: WeightRepositories(
        records: _FakeWeightRecordRepo(
          owner,
          clock: clock,
          weightKg: () => weightKg,
        ),
        goals: _FakeWeightGoalRepo(owner, clock: clock),
        authenticatedUserId: owner,
      ),
      clock: () {
        if (shouldThrow) {
          throw StateError('Network unavailable');
        }
        return clock();
      },
    );
  }

  double calories;
  int hydrationMl;
  double weightKg;
  bool shouldThrow = false;
  late final HomeDashboardRepository repository;
}

HomeDashboardDailySummary _fullSummary({
  required String owner,
  required DateTime date,
  double calories = 1650,
  int hydrationMl = 1800,
  double weightKg = 74.2,
  String workoutName = 'Upper Body',
}) {
  final now = DateTime.utc(2026, 4, 6, 9, 0);
  final day = stepsCalendarDate(date);
  return HomeDashboardDailySummary(
    date: day,
    workouts: HomeDashboardAvailable(
      HomeDashboardWorkoutSummary(
        completedStrengthSessions: const HomeDashboardAvailable(1),
        completedStrengthExercises: const HomeDashboardAvailable(5),
        completedStrengthDurationSeconds: const HomeDashboardAvailable(2400),
        estimatedStrengthDurationSeconds: const HomeDashboardAvailable(null),
        recentStrengthWorkoutName: HomeDashboardAvailable(workoutName),
        cardio: const HomeDashboardAvailable(
          CardioAnalytics(
            activityCount: 1,
            durationSeconds: 1800,
            distance: CardioMetricTotal(value: 4.5, recordedCount: 1),
            calories: CardioMetricTotal(value: 320, recordedCount: 1),
            byType: [],
          ),
        ),
      ),
    ),
    nutrition: HomeDashboardAvailable(
      HomeDashboardNutritionSummary(
        intake: DailyNutritionSummary(
          date: day,
          caloriesKcal: calories,
          proteinG: 120,
          carbohydratesG: 180,
          fatG: 50,
          entryCount: 3,
          mealCounts: {
            for (final t in MealType.values) t: t == MealType.lunch ? 3 : 0,
          },
          mealCalories: {
            for (final t in MealType.values)
              t: t == MealType.lunch ? calories : 0,
          },
        ),
        goals: HomeDashboardAvailable(
          NutritionGoals(
            userId: owner,
            dailyCaloriesKcal: 2100,
            dailyProteinG: 140,
            dailyCarbohydratesG: null,
            dailyFatG: null,
            createdAt: now,
            updatedAt: now,
          ),
        ),
      ),
    ),
    hydration: HomeDashboardAvailable(
      HomeDashboardHydrationSummary(
        consumedMl: hydrationMl,
        goal: HomeDashboardAvailable(
          HydrationGoal(
            userId: owner,
            targetMl: 2500,
            createdAt: now,
            updatedAt: now,
          ),
        ),
      ),
    ),
    steps: const HomeDashboardUnavailable(
      HomeDashboardUnavailableReason.unavailable,
    ),
    weight: HomeDashboardAvailable(
      HomeDashboardWeightSummary(
        latest: WeightRecord(
          id: '123e4567-e89b-42d3-a456-426614174111',
          ownerUserId: owner,
          weightKg: weightKg,
          measuredOn: day,
          createdAt: now,
          updatedAt: now,
        ),
        goal: HomeDashboardAvailable(
          WeightGoal(
            id: '123e4567-e89b-42d3-a456-426614174222',
            ownerUserId: owner,
            targetWeightKg: 72.0,
            goalCreatedOn: day,
            createdAt: now,
            updatedAt: now,
          ),
        ),
      ),
    ),
    fitnessTargets: HomeDashboardAvailable(
      FitnessTargets(
        userId: owner,
        dailyCalorieTarget: 2100,
        createdAt: now,
        updatedAt: now,
      ),
    ),
  );
}

Widget _wrapHome({
  required HomeDashboardRepository repo,
  required LocalHomeDailySummaryCache cache,
  required _MemKv kv,
  required DateTime Function() clock,
  AuthSessionController? authController,
}) {
  final home = HomePage(
    dashboardRepository: repo,
    dailySummaryCache: cache,
    checkpointStore: LocalStepCheckpointStore(store: kv),
    syncQueueStore: LocalStepSyncQueueStore(store: kv),
    clock: clock,
  );
  return FitTrackMotionScope(
    config: const FitTrackMotionConfig(reducedMotion: true),
    child: MaterialApp(
      theme: AppTheme.light,
      home: authController == null
          ? Scaffold(body: home)
          : AuthRepositoryScope(
              repository: null,
              sessionController: authController,
              child: Scaffold(body: home),
            ),
    ),
  );
}

void main() {
  group('LocalHomeDailySummaryCache', () {
    test('enforces owner isolation and exact calendar date', () async {
      final kv = _MemKv();
      final today = DateTime.utc(2026, 4, 6);
      final yesterday = DateTime.utc(2026, 4, 5);
      final cache = LocalHomeDailySummaryCache(
        store: kv,
        clock: () => DateTime.utc(2026, 4, 6, 11, 0),
      );

      await cache.writeAvailableSections(
        _ownerA,
        summary: _fullSummary(owner: _ownerA, date: today),
      );

      final foreign = await cache.restoreForFullTransientFailure(
        _ownerB,
        date: today,
        stepsSection: const HomeDashboardUnavailable(
          HomeDashboardUnavailableReason.unavailable,
        ),
      );
      expect(foreign, isNull);

      final staleDate = await cache.restoreForFullTransientFailure(
        _ownerA,
        date: today.add(const Duration(days: 1)),
        stepsSection: const HomeDashboardUnavailable(
          HomeDashboardUnavailableReason.unavailable,
        ),
      );
      expect(staleDate, isNull);

      final valid = await cache.restoreForFullTransientFailure(
        _ownerA,
        date: today,
        stepsSection: const HomeDashboardUnavailable(
          HomeDashboardUnavailableReason.unavailable,
        ),
      );
      expect(valid, isNotNull);
      expect(valid!.usedCache, isTrue);
      expect(valid.summary.hydration.isAvailable, isTrue);
      expect(valid.summary.nutrition.isAvailable, isTrue);
      expect(valid.summary.workouts.isAvailable, isTrue);
      expect(valid.summary.weight.isAvailable, isTrue);

      // Authoritative failure must never use cache.
      final authFailureSummary = HomeDashboardDailySummary(
        date: today,
        workouts: const HomeDashboardUnavailable(
          HomeDashboardUnavailableReason.permissionDenied,
        ),
        nutrition: const HomeDashboardUnavailable(
          HomeDashboardUnavailableReason.unauthenticated,
        ),
        hydration: const HomeDashboardUnavailable(
          HomeDashboardUnavailableReason.ownershipMismatch,
        ),
        steps: const HomeDashboardUnavailable(
          HomeDashboardUnavailableReason.unavailable,
        ),
        weight: const HomeDashboardUnavailable(
          HomeDashboardUnavailableReason.invalidData,
        ),
        fitnessTargets: const HomeDashboardUnavailable(
          HomeDashboardUnavailableReason.notConfigured,
        ),
      );
      final authRestore = await cache.restoreTransientSections(
        _ownerA,
        liveSummary: authFailureSummary,
      );
      expect(authRestore.usedCache, isFalse);

      // Writing an older date does not restore as today.
      await cache.writeAvailableSections(
        _ownerA,
        summary: _fullSummary(owner: _ownerA, date: yesterday),
      );
      expect(
        await cache.restoreForFullTransientFailure(
          _ownerA,
          date: today,
          stepsSection: const HomeDashboardUnavailable(
            HomeDashboardUnavailableReason.unavailable,
          ),
        ),
        isNull,
      );
    });

    test('preserves valid cached sections on partial failure and handles corrupt JSON', () async {
      final kv = _MemKv();
      final day = DateTime.utc(2026, 4, 6);
      final t1 = DateTime.utc(2026, 4, 6, 9, 0);
      final t2 = DateTime.utc(2026, 4, 6, 10, 0);
      final cache = LocalHomeDailySummaryCache(store: kv, clock: () => t2);

      await cache.writeAvailableSections(
        _ownerA,
        summary: _fullSummary(owner: _ownerA, date: day, hydrationMl: 1500),
        cachedAt: t1,
      );

      // Partial live load: hydration failed transiently while calories updated.
      final partialLive = HomeDashboardDailySummary(
        date: day,
        workouts: const HomeDashboardUnavailable(
          HomeDashboardUnavailableReason.unavailable,
        ),
        nutrition: HomeDashboardAvailable(
          HomeDashboardNutritionSummary(
            intake: DailyNutritionSummary(
              date: day,
              caloriesKcal: 1900,
              proteinG: 130,
              carbohydratesG: 200,
              fatG: 55,
              entryCount: 4,
              mealCounts: {
                for (final t in MealType.values)
                  t: t == MealType.dinner ? 4 : 0,
              },
              mealCalories: {
                for (final t in MealType.values)
                  t: t == MealType.dinner ? 1900 : 0,
              },
            ),
            goals: const HomeDashboardAvailable(null),
          ),
        ),
        hydration: const HomeDashboardUnavailable(
          HomeDashboardUnavailableReason.unavailable,
        ),
        steps: const HomeDashboardUnavailable(
          HomeDashboardUnavailableReason.unavailable,
        ),
        weight: const HomeDashboardUnavailable(
          HomeDashboardUnavailableReason.unavailable,
        ),
        fitnessTargets: const HomeDashboardUnavailable(
          HomeDashboardUnavailableReason.unavailable,
        ),
      );
      await cache.writeAvailableSections(
        _ownerA,
        summary: partialLive,
        cachedAt: t2,
      );
      final restored = await cache.restoreTransientSections(
        _ownerA,
        liveSummary: partialLive,
      );
      expect(restored.usedCache, isTrue);
      expect(
        (restored.summary.hydration
                as HomeDashboardAvailable<HomeDashboardHydrationSummary>)
            .value
            .consumedMl,
        1500,
      );
      expect(
        (restored.summary.nutrition
                as HomeDashboardAvailable<HomeDashboardNutritionSummary>)
            .value
            .intake
            .caloriesKcal,
        1900,
      );

      kv.values[LocalHomeDailySummaryCache.storageKeyForOwner(_ownerA)!] =
          '{corrupt';
      final corruptRestore = await cache.restoreForFullTransientFailure(
        _ownerA,
        date: day,
        stepsSection: const HomeDashboardUnavailable(
          HomeDashboardUnavailableReason.unavailable,
        ),
      );
      expect(corruptRestore, isNull);
    });
  });

  group('HomePage read-through cache widget behavior', () {
    testWidgets(
      'restores cached daily summary on cold restart while offline and hides on sign-out',
      (tester) async {
        final kv = _MemKv();
        final now = DateTime(2026, 4, 6, 12, 30);
        final authRepo = FakeAuthRepository(
          initialStatus: AuthSessionStatus.authenticated,
          initialUserId: _ownerA,
        );
        final authController = AuthSessionController(authRepo);
        await authController.start();

        final harness = _HomeDashboardTestHarness(
          owner: () => authController.userId,
          clock: () => now,
          hydrationMl: 1800,
          weightKg: 74.2,
        );
        addTearDown(harness.repository.dispose);

        final cache = LocalHomeDailySummaryCache(store: kv, clock: () => now);
        await tester.pumpWidget(
          _wrapHome(
            repo: harness.repository,
            cache: cache,
            kv: kv,
            clock: () => now,
            authController: authController,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('home_cached_banner')), findsNothing);
        expect(find.text('1,650 kcal'), findsOneWidget);
        expect(find.text('1.80 L'), findsOneWidget);

        // Recreate HomePage completely (cold restart) while offline.
        harness.shouldThrow = true;
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();

        await tester.pumpWidget(
          _wrapHome(
            repo: harness.repository,
            cache: LocalHomeDailySummaryCache(store: kv, clock: () => now),
            kv: kv,
            clock: () => now,
            authController: authController,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('home_cached_banner')), findsOneWidget);
        expect(find.text('Showing cached data'), findsOneWidget);
        expect(find.text('1,650 kcal'), findsOneWidget);
        expect(find.text('1.80 L'), findsOneWidget);
        expect(find.text('74.20 kg'), findsOneWidget);

        // Signing out clears displayed cached metrics immediately.
        authRepo.emitSession(AuthSessionStatus.unauthenticated);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('home_cached_banner')), findsNothing);
        expect(find.text('1,650 kcal'), findsNothing);
        expect(find.text('1.80 L'), findsNothing);
      },
    );

    testWidgets(
      'clears cached banner on online recovery and rejects stale date or foreign owner offline',
      (tester) async {
        final kv = _MemKv();
        var currentNow = DateTime(2026, 4, 6, 12, 30);
        final authRepo = FakeAuthRepository(
          initialStatus: AuthSessionStatus.authenticated,
          initialUserId: _ownerA,
        );
        final authController = AuthSessionController(authRepo);
        await authController.start();
        addTearDown(() async {
          authController.dispose();
          await authRepo.changes.close();
        });

        final harness = _HomeDashboardTestHarness(
          owner: () => authController.userId,
          clock: () => currentNow,
          calories: 1650,
          hydrationMl: 1800,
          weightKg: 74.2,
        );
        addTearDown(harness.repository.dispose);

        await tester.pumpWidget(
          _wrapHome(
            repo: harness.repository,
            cache: LocalHomeDailySummaryCache(
              store: kv,
              clock: () => currentNow,
            ),
            kv: kv,
            clock: () => currentNow,
            authController: authController,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('1,650 kcal'), findsOneWidget);

        // Cold restart offline shows cached data banner.
        harness.shouldThrow = true;
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await tester.pumpWidget(
          _wrapHome(
            repo: harness.repository,
            cache: LocalHomeDailySummaryCache(
              store: kv,
              clock: () => currentNow,
            ),
            kv: kv,
            clock: () => currentNow,
            authController: authController,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('home_cached_banner')), findsOneWidget);
        expect(find.text('1,650 kcal'), findsOneWidget);

        // Switching to Owner B offline clears cached banner and never leaks Owner A.
        authRepo.emitSession(AuthSessionStatus.authenticated, userId: _ownerB);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('home_cached_banner')), findsNothing);
        expect(find.text('1,650 kcal'), findsNothing);
        expect(find.text('1.80 L'), findsNothing);

        // Switch back to Owner A, then recover online with updated values.
        authRepo.emitSession(AuthSessionStatus.authenticated, userId: _ownerA);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('home_cached_banner')), findsOneWidget);

        harness
          ..shouldThrow = false
          ..calories = 2050
          ..hydrationMl = 2200
          ..weightKg = 73.5;
        await tester.tap(find.byKey(const Key('home_cached_retry')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('home_cached_banner')), findsNothing);
        expect(find.text('2,050 kcal'), findsOneWidget);
        expect(find.text('2.20 L'), findsOneWidget);
        expect(find.text('73.50 kg'), findsOneWidget);

        // Next calendar day offline must NOT reuse yesterday's cached summary.
        currentNow = DateTime(2026, 4, 7, 8, 0);
        harness.shouldThrow = true;
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await tester.pumpWidget(
          _wrapHome(
            repo: harness.repository,
            cache: LocalHomeDailySummaryCache(
              store: kv,
              clock: () => currentNow,
            ),
            kv: kv,
            clock: () => currentNow,
            authController: authController,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('home_cached_banner')), findsNothing);
        expect(find.text('2,050 kcal'), findsNothing);
        expect(find.text('2.20 L'), findsNothing);
      },
    );
  });
}
