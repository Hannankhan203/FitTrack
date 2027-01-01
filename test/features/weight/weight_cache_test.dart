import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/storage/owner_scoped_json_cache.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/auth/presentation/auth_repository_scope.dart';
import 'package:fittrack/features/weight/data/local_latest_weight_cache.dart';
import 'package:fittrack/features/weight/domain/weight_goal.dart';
import 'package:fittrack/features/weight/domain/weight_record.dart';
import 'package:fittrack/features/weight/domain/weight_repository.dart';
import 'package:fittrack/features/weight/presentation/weight_management_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../fakes/fake_auth_repository.dart';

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

class _FakeWeightRecords implements WeightRecordRepository {
  List<WeightRecord> values = const [];
  WeightFailureKind? failureKind;
  bool shouldThrow = false;

  @override
  Future<WeightResult<List<WeightRecord>>> listHistory({
    DateTime? from,
    DateTime? through,
    DateTime? beforeDate,
    String? beforeId,
    int limit = 30,
  }) async {
    if (shouldThrow) throw StateError('offline');
    if (failureKind != null) return WeightFailure(failureKind!);
    return WeightSuccess(values.take(limit).toList());
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeWeightGoals implements WeightGoalRepository {
  WeightGoal? goal;
  WeightFailureKind? failureKind;

  @override
  Future<WeightResult<WeightGoal?>> getCurrent() async {
    if (failureKind != null) return WeightFailure(failureKind!);
    return WeightSuccess(goal);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

WeightRecord _record({
  required String id,
  required String owner,
  required DateTime measuredOn,
  double kg = 76.4,
}) {
  final ts = DateTime.utc(2026, 4, 6, 8, 0);
  return WeightRecord(
    id: id,
    ownerUserId: owner,
    weightKg: kg,
    measuredOn: measuredOn,
    createdAt: ts,
    updatedAt: ts,
  );
}

void main() {
  group('LocalLatestWeightCache unit tests', () {
    test('retains older-date measurements, distinguishes authoritative null, and enforces owner isolation', () async {
      final kv = _MemKv();
      final cache = LocalLatestWeightCache(
        store: kv,
        clock: () => DateTime.utc(2026, 4, 6, 10, 0),
      );

      // Authoritative null ("No weight recorded") vs cache miss.
      expect(await cache.read(_ownerA), isNull);
      await cache.write(_ownerA, latest: null);
      final cachedNull = await cache.read(_ownerA);
      expect(cachedNull, isNotNull);
      expect(cachedNull!.value, isNull);

      // Latest record from several days ago remains valid.
      final olderRecord = _record(
        id: '123e4567-e89b-42d3-a456-426614174501',
        owner: _ownerA,
        measuredOn: DateTime.utc(2026, 3, 28),
        kg: 76.4,
      );
      await cache.write(_ownerA, latest: olderRecord);
      final cachedRecord = await cache.read(_ownerA);
      expect(cachedRecord, isNotNull);
      expect(cachedRecord!.value?.weightKg, 76.4);

      // Foreign owner cannot read Owner A's cache.
      expect(await cache.read(_ownerB), isNull);

      // Corrupt JSON fails safely.
      kv.values[LocalLatestWeightCache.storageKeyForOwner(_ownerA)!] = '{bad';
      expect(await cache.read(_ownerA), isNull);
    });
  });

  group('WeightManagementPage read-through cache widget tests', () {
    testWidgets(
      'restores latest weight on offline restart, blocks foreign owner & auth errors, and clears on sign-out',
      (tester) async {
        final kv = _MemKv();
        final now = DateTime(2026, 4, 6, 16, 0);
        final authRepo = FakeAuthRepository(
          initialStatus: AuthSessionStatus.authenticated,
          initialUserId: _ownerA,
        );
        final authController = AuthSessionController(authRepo);
        await authController.start();

        final recordsRepo = _FakeWeightRecords()
          ..values = [
            _record(
              id: '123e4567-e89b-42d3-a456-426614174502',
              owner: _ownerA,
              measuredOn: DateTime.utc(2026, 4, 1),
              kg: 75.8,
            ),
          ];
        final goalsRepo = _FakeWeightGoals();

        Widget buildApp() => FitTrackMotionScope(
          config: const FitTrackMotionConfig(reducedMotion: true),
          child: MaterialApp(
            theme: AppTheme.light,
            home: AuthRepositoryScope(
              repository: authRepo,
              sessionController: authController,
              child: WeightManagementPage(
                repositories: WeightRepositories(
                  records: recordsRepo,
                  goals: goalsRepo,
                  authenticatedUserId: () => authController.userId,
                ),
                cache: LocalLatestWeightCache(store: kv, clock: () => now),
                clock: () => now,
              ),
            ),
          ),
        );

        // Online load caches latest measurement.
        await tester.pumpWidget(buildApp());
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('weight_latest_value')), findsOneWidget);
        expect(find.text('75.8 kg'), findsWidgets);
        expect(find.byKey(const Key('weight_cached_banner')), findsNothing);

        // Cold restart while offline restores latest cached weight + cached notices.
        recordsRepo.failureKind = WeightFailureKind.unavailable;
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();

        await tester.pumpWidget(buildApp());
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('weight_cached_banner')), findsOneWidget);
        expect(
          find.byKey(const Key('weight_cached_history_notice')),
          findsOneWidget,
        );
        expect(find.text('75.8 kg'), findsWidgets);

        // Authoritative failure must never use cache.
        recordsRepo.failureKind = WeightFailureKind.permissionDenied;
        await tester.tap(find.byKey(const Key('weight_cached_retry')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('weight_load_error')), findsOneWidget);
        expect(find.text('75.8 kg'), findsNothing);

        // Foreign account offline cannot read Owner A's cached weight.
        recordsRepo.failureKind = WeightFailureKind.unavailable;
        authRepo.emitSession(AuthSessionStatus.authenticated, userId: _ownerB);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('weight_load_error')), findsOneWidget);
        expect(find.text('75.8 kg'), findsNothing);

        // Sign-out clears cached weight state.
        authRepo.emitSession(AuthSessionStatus.unauthenticated);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('weight_cached_banner')), findsNothing);
      },
    );

    testWidgets(
      'replaces cached latest weight and clears cached notices on online recovery',
      (tester) async {
        final kv = _MemKv();
        final now = DateTime(2026, 4, 6, 16, 0);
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

        final cache = LocalLatestWeightCache(store: kv, clock: () => now);
        await cache.write(
          _ownerA,
          latest: _record(
            id: '123e4567-e89b-42d3-a456-426614174503',
            owner: _ownerA,
            measuredOn: DateTime.utc(2026, 4, 1),
            kg: 75.8,
          ),
          cachedAt: now,
        );

        final recordsRepo = _FakeWeightRecords()
          ..failureKind = WeightFailureKind.unavailable;
        final goalsRepo = _FakeWeightGoals();

        await tester.pumpWidget(
          FitTrackMotionScope(
            config: const FitTrackMotionConfig(reducedMotion: true),
            child: MaterialApp(
              theme: AppTheme.light,
              home: AuthRepositoryScope(
                repository: authRepo,
                sessionController: authController,
                child: WeightManagementPage(
                  repositories: WeightRepositories(
                    records: recordsRepo,
                    goals: goalsRepo,
                    authenticatedUserId: () => authController.userId,
                  ),
                  cache: cache,
                  clock: () => now,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('weight_cached_banner')), findsOneWidget);
        expect(
          find.byKey(const Key('weight_cached_history_notice')),
          findsOneWidget,
        );
        expect(find.text('75.8 kg'), findsWidgets);

        // Connectivity returns with fresh weight measurement.
        recordsRepo
          ..failureKind = null
          ..values = [
            _record(
              id: '123e4567-e89b-42d3-a456-426614174504',
              owner: _ownerA,
              measuredOn: DateTime.utc(2026, 4, 6),
              kg: 74.1,
            ),
          ];
        await tester.tap(find.byKey(const Key('weight_cached_retry')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('weight_cached_banner')), findsNothing);
        expect(
          find.byKey(const Key('weight_cached_history_notice')),
          findsNothing,
        );
        expect(find.text('74.1 kg'), findsWidgets);
      },
    );
  });

  test(
    'LocalLatestWeightCache degrades gracefully when storage throws',
    () async {
      final cache = LocalLatestWeightCache(
        store: _ThrowingKv(),
        clock: () => DateTime.utc(2026, 4, 6, 10),
      );
      await cache.write(_ownerA, latest: null);
      expect(await cache.read(_ownerA), isNull);
    },
  );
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
