import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/storage/owner_scoped_json_cache.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/auth/presentation/auth_repository_scope.dart';
import 'package:fittrack/features/hydration/data/local_hydration_cache.dart';
import 'package:fittrack/features/hydration/domain/hydration_entry.dart';
import 'package:fittrack/features/hydration/domain/hydration_goal.dart';
import 'package:fittrack/features/hydration/domain/hydration_repository.dart';
import 'package:fittrack/features/hydration/domain/hydration_values.dart';
import 'package:fittrack/features/hydration/presentation/hydration_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../fakes/fake_auth_repository.dart';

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

class _FakeHydrationEntries implements HydrationEntryRepository {
  List<HydrationEntry> entries = const [];
  HydrationFailureKind? failureKind;
  bool shouldThrow = false;

  @override
  Future<HydrationResult<List<HydrationEntry>>> getForDate(
    DateTime date,
  ) async {
    if (shouldThrow) throw StateError('offline');
    if (failureKind != null) return HydrationFailure(failureKind!);
    final target = hydrationCalendarDate(date);
    return HydrationSuccess(
      entries.where((e) => e.consumedDate == target).toList(),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHydrationGoals implements HydrationGoalRepository {
  HydrationGoal? goal;
  HydrationFailureKind? failureKind;
  bool shouldThrow = false;

  @override
  Future<HydrationResult<HydrationGoal?>> getCurrent() async {
    if (shouldThrow) throw StateError('offline');
    if (failureKind != null) return HydrationFailure(failureKind!);
    return HydrationSuccess(goal);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

HydrationEntry _entry({
  required String id,
  required String owner,
  required DateTime date,
  int amountMl = 350,
}) {
  final ts = DateTime.utc(date.year, date.month, date.day, 10, 0);
  return HydrationEntry(
    id: id,
    userId: owner,
    amountMl: amountMl,
    consumedDate: hydrationCalendarDate(date),
    consumedAt: ts,
    createdAt: ts,
    updatedAt: ts,
  );
}

HydrationGoal _goal(String owner, {int targetMl = 2500}) {
  final ts = DateTime.utc(2026, 4, 6, 8, 0);
  return HydrationGoal(
    userId: owner,
    targetMl: targetMl,
    createdAt: ts,
    updatedAt: ts,
  );
}

void main() {
  group('LocalHydrationCache unit tests', () {
    test('separates today entries from account goal and distinguishes 0/null from misses', () async {
      final kv = _MemKv();
      final today = DateTime.utc(2026, 4, 6);
      final tomorrow = DateTime.utc(2026, 4, 7);
      final cache = LocalHydrationCache(
        store: kv,
        clock: () => DateTime.utc(2026, 4, 6, 12, 0),
      );

      // Authoritative empty day (`[]` -> 0 ml) and authoritative `null` goal ("Not set").
      await cache.writeTodayEntries(
        _ownerA,
        todayDate: today,
        entries: const [],
      );
      await cache.writeGoal(_ownerA, goal: null);

      final emptyToday = await cache.readTodayEntries(
        _ownerA,
        todayDate: today,
      );
      expect(emptyToday, isNotNull);
      expect(emptyToday!.value, isEmpty);

      final unsetGoal = await cache.readGoal(_ownerA);
      expect(unsetGoal, isNotNull);
      expect(unsetGoal!.value, isNull);

      // Stale date rejects today's entries while account-level goal remains valid across dates.
      expect(
        await cache.readTodayEntries(_ownerA, todayDate: tomorrow),
        isNull,
      );
      expect(await cache.readGoal(_ownerA), isNotNull);

      // Owner isolation blocks foreign account.
      expect(await cache.readTodayEntries(_ownerB, todayDate: today), isNull);
      expect(await cache.readGoal(_ownerB), isNull);

      // Corrupted JSON fails safely.
      kv.values[LocalHydrationCache.entriesStorageKeyForOwner(_ownerA)!] =
          '{bad';
      kv.values[LocalHydrationCache.goalStorageKeyForOwner(_ownerA)!] = '{bad';
      expect(await cache.readTodayEntries(_ownerA, todayDate: today), isNull);
      expect(await cache.readGoal(_ownerA), isNull);
    });
  });

  group('HydrationPage read-through cache widget tests', () {
    testWidgets(
      'restores today entries & goal offline, enforces date/owner isolation, and ignores authoritative failures',
      (tester) async {
        final kv = _MemKv();
        final now = DateTime(2026, 4, 6, 14, 15);
        final today = DateTime(now.year, now.month, now.day);
        final authRepo = FakeAuthRepository(
          initialStatus: AuthSessionStatus.authenticated,
          initialUserId: _ownerA,
        );
        final authController = AuthSessionController(authRepo);
        await authController.start();

        final entriesRepo = _FakeHydrationEntries()
          ..entries = [
            _entry(
              id: '123e4567-e89b-42d3-a456-426614174301',
              owner: _ownerA,
              date: today,
              amountMl: 600,
            ),
          ];
        final goalsRepo = _FakeHydrationGoals()
          ..goal = _goal(_ownerA, targetMl: 2400);

        Widget buildApp() => FitTrackMotionScope(
          config: const FitTrackMotionConfig(reducedMotion: true),
          child: MaterialApp(
            theme: AppTheme.light,
            home: AuthRepositoryScope(
              repository: authRepo,
              sessionController: authController,
              child: HydrationPage(
                entryRepository: entriesRepo,
                goalRepository: goalsRepo,
                cache: LocalHydrationCache(store: kv, clock: () => now),
                clock: () => now,
              ),
            ),
          ),
        );

        // Online load populates caches.
        await tester.pumpWidget(buildApp());
        await tester.pumpAndSettle();
        expect(
          tester.widget<Text>(find.byKey(const Key('hydration_total'))).data,
          '600 ml',
        );
        expect(find.text('2400 ml'), findsOneWidget);
        expect(find.byKey(const Key('hydration_cached_banner')), findsNothing);

        // Cold restart while offline restores today's total and account goal.
        entriesRepo.failureKind = HydrationFailureKind.unavailable;
        goalsRepo.failureKind = HydrationFailureKind.unavailable;
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();

        await tester.pumpWidget(buildApp());
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('hydration_cached_banner')),
          findsOneWidget,
        );
        expect(find.text('Showing cached data'), findsOneWidget);
        expect(
          tester.widget<Text>(find.byKey(const Key('hydration_total'))).data,
          '600 ml',
        );
        expect(find.text('2400 ml'), findsOneWidget);

        // Yesterday does NOT reuse today's cached entries while offline.
        await tester.tap(find.byKey(const Key('hydration_previous_day')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('hydration_load_error')), findsOneWidget);

        // Return to today and trigger an authoritative failure -> must NEVER use cache.
        await tester.tap(find.byKey(const Key('hydration_next_day')));
        await tester.pumpAndSettle();
        entriesRepo.failureKind = HydrationFailureKind.permissionDenied;
        goalsRepo.failureKind = HydrationFailureKind.permissionDenied;
        await tester.tap(find.byKey(const Key('hydration_cached_retry')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('hydration_load_error')), findsOneWidget);
        expect(find.text('600 ml'), findsNothing);

        // Account switch to Owner B offline must not expose Owner A's cache.
        entriesRepo.failureKind = HydrationFailureKind.unavailable;
        goalsRepo.failureKind = HydrationFailureKind.unavailable;
        authRepo.emitSession(AuthSessionStatus.authenticated, userId: _ownerB);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('hydration_load_error')), findsOneWidget);
        expect(find.text('600 ml'), findsNothing);
        expect(find.text('2400 ml'), findsNothing);

        // Sign-out clears any in-memory cached state.
        authRepo.emitSession(AuthSessionStatus.unauthenticated);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('hydration_cached_banner')), findsNothing);
      },
    );

    testWidgets(
      'replaces cached values and clears banner when connectivity returns',
      (tester) async {
        final kv = _MemKv();
        final now = DateTime(2026, 4, 6, 14, 15);
        final today = DateTime(now.year, now.month, now.day);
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

        final cache = LocalHydrationCache(store: kv, clock: () => now);
        await cache.writeTodayEntries(
          _ownerA,
          todayDate: today,
          entries: [
            _entry(
              id: '123e4567-e89b-42d3-a456-426614174302',
              owner: _ownerA,
              date: today,
              amountMl: 600,
            ),
          ],
          cachedAt: now,
        );
        await cache.writeGoal(
          _ownerA,
          goal: _goal(_ownerA, targetMl: 2400),
          cachedAt: now,
        );

        final entriesRepo = _FakeHydrationEntries()
          ..failureKind = HydrationFailureKind.unavailable;
        final goalsRepo = _FakeHydrationGoals()
          ..failureKind = HydrationFailureKind.unavailable;

        await tester.pumpWidget(
          FitTrackMotionScope(
            config: const FitTrackMotionConfig(reducedMotion: true),
            child: MaterialApp(
              theme: AppTheme.light,
              home: AuthRepositoryScope(
                repository: authRepo,
                sessionController: authController,
                child: HydrationPage(
                  entryRepository: entriesRepo,
                  goalRepository: goalsRepo,
                  cache: cache,
                  clock: () => now,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('hydration_cached_banner')),
          findsOneWidget,
        );
        expect(
          tester.widget<Text>(find.byKey(const Key('hydration_total'))).data,
          '600 ml',
        );

        // Connectivity returns with updated intake and goal.
        entriesRepo
          ..failureKind = null
          ..entries = [
            _entry(
              id: '123e4567-e89b-42d3-a456-426614174303',
              owner: _ownerA,
              date: today,
              amountMl: 950,
            ),
          ];
        goalsRepo
          ..failureKind = null
          ..goal = _goal(_ownerA, targetMl: 2800);

        await tester.tap(find.byKey(const Key('hydration_cached_retry')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('hydration_cached_banner')), findsNothing);
        expect(
          tester.widget<Text>(find.byKey(const Key('hydration_total'))).data,
          '950 ml',
        );
        expect(find.text('2800 ml'), findsOneWidget);
      },
    );
  });

  test('LocalHydrationCache degrades gracefully when storage throws', () async {
    final throwingStore = _ThrowingKv();
    final today = DateTime.utc(2026, 4, 6);
    final cache = LocalHydrationCache(
      store: throwingStore,
      clock: () => DateTime.utc(2026, 4, 6, 12),
    );
    await cache.writeTodayEntries(_ownerA, todayDate: today, entries: const []);
    await cache.writeGoal(_ownerA, goal: null);
    expect(await cache.readTodayEntries(_ownerA, todayDate: today), isNull);
    expect(await cache.readGoal(_ownerA), isNull);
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
