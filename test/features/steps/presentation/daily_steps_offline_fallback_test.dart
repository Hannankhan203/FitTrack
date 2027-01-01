import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/auth/presentation/auth_repository_scope.dart';
import 'package:fittrack/features/steps/data/local_daily_step_activity_store.dart';
import 'package:fittrack/features/steps/data/local_step_checkpoint_store.dart';
import 'package:fittrack/features/steps/data/local_step_sync_queue_store.dart';
import 'package:fittrack/features/steps/domain/daily_step_activity.dart';
import 'package:fittrack/features/steps/domain/daily_step_checkpoint.dart';
import 'package:fittrack/features/steps/domain/daily_step_record.dart';
import 'package:fittrack/features/steps/domain/daily_steps_repository.dart';
import 'package:fittrack/features/steps/domain/daily_steps_values.dart';
import 'package:fittrack/features/steps/domain/pending_step_sync_batch.dart';
import 'package:fittrack/features/steps/domain/step_goal.dart';
import 'package:fittrack/features/steps/domain/step_tracking_models.dart';
import 'package:fittrack/features/steps/presentation/daily_steps_page.dart';
import 'package:fittrack/features/steps/presentation/daily_steps_repository_scope.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../fakes/fake_auth_repository.dart';
import '../support/fake_daily_steps_repository.dart';

const _ownerA = '123e4567-e89b-42d3-a456-426614174000';
const _ownerB = '123e4567-e89b-42d3-a456-426614174001';

DateTime _today() {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
}

DateTime _yesterday() => _today().subtract(const Duration(days: 1));

class _MemKv
    implements
        StepCheckpointKeyValueStore,
        StepSyncQueueKeyValueStore,
        StepActivityKeyValueStore {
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

DailyStepCheckpoint _checkpoint({
  required String owner,
  required DateTime date,
  required int steps,
  required DateTime updatedAt,
  bool pendingSync = true,
  int? lastSyncedSteps,
  String? lastSyncedRecordId,
  DateTime? lastSyncedUpdatedAt,
}) => DailyStepCheckpoint(
  ownerUserId: owner,
  calendarDate: date,
  accumulatedSteps: steps,
  sensorKind: StepSensorKind.stepCounter,
  updatedAt: updatedAt,
  pendingSync: pendingSync,
  lastSyncedSteps: lastSyncedSteps,
  lastSyncedRecordId: lastSyncedRecordId,
  lastSyncedUpdatedAt: lastSyncedUpdatedAt,
);

PendingStepSyncBatch _batch({
  required String owner,
  required DateTime date,
  required int targetSteps,
  required DateTime updatedAt,
  int revision = 1,
}) => PendingStepSyncBatch(
  batchId: PendingStepSyncBatch.buildBatchId(
    ownerUserId: owner,
    calendarDate: date,
    revision: revision,
  ),
  ownerUserId: owner,
  calendarDate: date,
  targetStepCount: targetSteps,
  firstQueuedAt: updatedAt.subtract(const Duration(minutes: 5)),
  lastUpdatedAt: updatedAt,
);

DailyStepActivity _activity({
  required String owner,
  required DateTime date,
  required int morningSteps,
  required int durationMinutes,
  required DateTime updatedAt,
}) {
  final hours = List<int>.filled(DailyStepActivity.hoursInDay, 0);
  hours[8] = morningSteps;
  return DailyStepActivity(
    ownerUserId: owner,
    calendarDate: date,
    hourlySteps: hours,
    estimatedActiveDurationMs: Duration(minutes: durationMinutes)
        .inMilliseconds,
    source: DailyStepActivitySource.sensorCounter,
    completeness: DailyStepActivityCompleteness.complete,
    updatedAt: updatedAt,
  );
}

DailyStepRecord _record({
  required int count,
  required DateTime date,
  String owner = _ownerA,
  StepRecordingSource source = StepRecordingSource.device,
  DateTime? updatedAt,
}) {
  final ts = (updatedAt ?? DateTime.utc(2026, 12, 30, 8)).toUtc();
  return DailyStepRecord(
    id: '123e4567-e89b-42d3-a456-426614174110',
    ownerUserId: owner,
    calendarDate: stepsCalendarDate(date),
    stepCount: count,
    source: source,
    createdAt: ts,
    updatedAt: ts,
  );
}

StepGoal _goal(int target, {String owner = _ownerA}) => StepGoal(
  userId: owner,
  dailyTarget: target,
  createdAt: DateTime.utc(2026, 1, 1),
  updatedAt: DateTime.utc(2026, 1, 1),
);

Widget _wrapPage({
  required FakeDailyStepsRepository repository,
  required AuthSessionController sessionController,
  required LocalStepCheckpointStore checkpointStore,
  required LocalStepSyncQueueStore syncQueueStore,
  required LocalDailyStepActivityStore activityStore,
}) => FitTrackMotionScope(
  config: const FitTrackMotionConfig(reducedMotion: true),
  child: AuthRepositoryScope(
    repository: null,
    sessionController: sessionController,
    child: DailyStepsRepositoryScope(
      repository: repository,
      child: MaterialApp(
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        home: DailyStepsPage(
          checkpointStore: checkpointStore,
          syncQueueStore: syncQueueStore,
          activityStore: activityStore,
        ),
      ),
    ),
  ),
);

String? _textOf(WidgetTester tester, Key key) =>
    tester.widget<Text>(find.byKey(key)).data;

void main() {
  group('DailyStepsPage offline local fallback', () {
    testWidgets(
      'displays same-day local checkpoint steps and hourly activity on transient failure without full-page error',
      (tester) async {
        final kv = _MemKv();
        final checkpointStore = LocalStepCheckpointStore(store: kv);
        final syncQueueStore = LocalStepSyncQueueStore(store: kv);
        final activityStore = LocalDailyStepActivityStore(store: kv);
        final now = DateTime.utc(2026, 12, 31, 10);

        await checkpointStore.save(
          _checkpoint(
            owner: _ownerA,
            date: _today(),
            steps: 5400,
            updatedAt: now,
          ),
        );
        await activityStore.save(
          _activity(
            owner: _ownerA,
            date: _today(),
            morningSteps: 1800,
            durationMinutes: 18,
            updatedAt: now,
          ),
        );

        final authRepo = FakeAuthRepository(
          initialStatus: AuthSessionStatus.authenticated,
          initialUserId: _ownerA,
        );
        final session = AuthSessionController(authRepo);
        await session.start();
        addTearDown(() async {
          session.dispose();
          await authRepo.changes.close();
        });

        final stepsRepo = FakeDailyStepsRepository()
          ..recordReadFailure = DailyStepsFailureKind.unavailable
          ..goalReadFailure = DailyStepsFailureKind.unavailable;

        await tester.pumpWidget(
          _wrapPage(
            repository: stepsRepo,
            sessionController: session,
            checkpointStore: checkpointStore,
            syncQueueStore: syncQueueStore,
            activityStore: activityStore,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('daily_steps_error')), findsNothing);
        expect(
          find.byKey(const Key('daily_steps_offline_banner')),
          findsOneWidget,
        );
        expect(_textOf(tester, const Key('daily_steps_count')), '5,400');
        expect(
          _textOf(tester, const Key('daily_steps_source_label')),
          'Saved on device · Pending sync',
        );
        expect(
          _textOf(tester, const Key('daily_steps_estimated_walking_time')),
          '18m',
        );
        expect(
          find.byKey(const Key('daily_steps_hourly_unavailable')),
          findsNothing,
        );
        expect(
          _textOf(tester, const Key('daily_steps_streak_status')),
          'Full streak history temporarily unavailable',
        );
      },
    );

    testWidgets(
      'selects freshest cumulative total without double-counting checkpoint, queue, or hourly activity',
      (tester) async {
        final kv = _MemKv();
        final checkpointStore = LocalStepCheckpointStore(store: kv);
        final syncQueueStore = LocalStepSyncQueueStore(store: kv);
        final activityStore = LocalDailyStepActivityStore(store: kv);
        final t1 = DateTime.utc(2026, 12, 31, 9);
        final t2 = DateTime.utc(2026, 12, 31, 9, 30);

        await checkpointStore.save(
          _checkpoint(
            owner: _ownerA,
            date: _today(),
            steps: 3000,
            updatedAt: t1,
          ),
        );
        await syncQueueStore.enqueueOrCoalesce(
          batch: _batch(
            owner: _ownerA,
            date: _today(),
            targetSteps: 4200,
            updatedAt: t2,
          ),
        );
        await activityStore.save(
          _activity(
            owner: _ownerA,
            date: _today(),
            morningSteps: 2500,
            durationMinutes: 25,
            updatedAt: t2,
          ),
        );

        final authRepo = FakeAuthRepository(
          initialStatus: AuthSessionStatus.authenticated,
          initialUserId: _ownerA,
        );
        final session = AuthSessionController(authRepo);
        await session.start();
        addTearDown(() async {
          session.dispose();
          await authRepo.changes.close();
        });

        final stepsRepo = FakeDailyStepsRepository()
          ..recordReadFailure = DailyStepsFailureKind.unavailable
          ..goalReadFailure = DailyStepsFailureKind.unavailable;

        await tester.pumpWidget(
          _wrapPage(
            repository: stepsRepo,
            sessionController: session,
            checkpointStore: checkpointStore,
            syncQueueStore: syncQueueStore,
            activityStore: activityStore,
          ),
        );
        await tester.pumpAndSettle();

        // Must be 4,200 (newer queue total), NOT 3,000 + 4,200 + 2,500.
        expect(_textOf(tester, const Key('daily_steps_count')), '4,200');
        expect(find.text('9,700'), findsNothing);
        expect(find.text('7,200'), findsNothing);
        expect(find.text('6,700'), findsNothing);
      },
    );

    testWidgets(
      'never displays previous-day checkpoint, queue, or activity as today',
      (tester) async {
        final kv = _MemKv();
        final checkpointStore = LocalStepCheckpointStore(store: kv);
        final syncQueueStore = LocalStepSyncQueueStore(store: kv);
        final activityStore = LocalDailyStepActivityStore(store: kv);
        final yesterdayTs = DateTime.utc(2026, 12, 30, 21);

        await checkpointStore.save(
          _checkpoint(
            owner: _ownerA,
            date: _yesterday(),
            steps: 8500,
            updatedAt: yesterdayTs,
          ),
        );
        await syncQueueStore.enqueueOrCoalesce(
          batch: _batch(
            owner: _ownerA,
            date: _yesterday(),
            targetSteps: 9100,
            updatedAt: yesterdayTs,
          ),
        );
        await activityStore.save(
          _activity(
            owner: _ownerA,
            date: _yesterday(),
            morningSteps: 4000,
            durationMinutes: 40,
            updatedAt: yesterdayTs,
          ),
        );

        final authRepo = FakeAuthRepository(
          initialStatus: AuthSessionStatus.authenticated,
          initialUserId: _ownerA,
        );
        final session = AuthSessionController(authRepo);
        await session.start();
        addTearDown(() async {
          session.dispose();
          await authRepo.changes.close();
        });

        final stepsRepo = FakeDailyStepsRepository()
          ..recordReadFailure = DailyStepsFailureKind.unavailable
          ..goalReadFailure = DailyStepsFailureKind.unavailable;

        await tester.pumpWidget(
          _wrapPage(
            repository: stepsRepo,
            sessionController: session,
            checkpointStore: checkpointStore,
            syncQueueStore: syncQueueStore,
            activityStore: activityStore,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('daily_steps_error')), findsOneWidget);
        expect(find.text('8,500'), findsNothing);
        expect(find.text('9,100'), findsNothing);
        expect(find.text('40m'), findsNothing);
      },
    );

    testWidgets(
      'activity-only local data restores hourly card without fabricating a daily step total',
      (tester) async {
        final kv = _MemKv();
        final checkpointStore = LocalStepCheckpointStore(store: kv);
        final syncQueueStore = LocalStepSyncQueueStore(store: kv);
        final activityStore = LocalDailyStepActivityStore(store: kv);

        await activityStore.save(
          _activity(
            owner: _ownerA,
            date: _today(),
            morningSteps: 1500,
            durationMinutes: 15,
            updatedAt: DateTime.utc(2026, 12, 31, 9),
          ),
        );

        final authRepo = FakeAuthRepository(
          initialStatus: AuthSessionStatus.authenticated,
          initialUserId: _ownerA,
        );
        final session = AuthSessionController(authRepo);
        await session.start();
        addTearDown(() async {
          session.dispose();
          await authRepo.changes.close();
        });

        final stepsRepo = FakeDailyStepsRepository()
          ..recordReadFailure = DailyStepsFailureKind.unavailable
          ..goalReadFailure = DailyStepsFailureKind.unavailable;

        await tester.pumpWidget(
          _wrapPage(
            repository: stepsRepo,
            sessionController: session,
            checkpointStore: checkpointStore,
            syncQueueStore: syncQueueStore,
            activityStore: activityStore,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('daily_steps_error')), findsNothing);
        expect(
          find.byKey(const Key('daily_steps_offline_banner')),
          findsOneWidget,
        );
        expect(_textOf(tester, const Key('daily_steps_count')), 'Not recorded');
        expect(
          _textOf(tester, const Key('daily_steps_estimated_walking_time')),
          '15m',
        );
        expect(find.text('1,500'), findsNothing);
      },
    );

    testWidgets(
      'remote success remains authoritative, clears offline banner, and preserves online refresh',
      (tester) async {
        final kv = _MemKv();
        final checkpointStore = LocalStepCheckpointStore(store: kv);
        final syncQueueStore = LocalStepSyncQueueStore(store: kv);
        final activityStore = LocalDailyStepActivityStore(store: kv);

        await checkpointStore.save(
          _checkpoint(
            owner: _ownerA,
            date: _today(),
            steps: 3200,
            updatedAt: DateTime.utc(2026, 12, 31, 9),
          ),
        );

        final authRepo = FakeAuthRepository(
          initialStatus: AuthSessionStatus.authenticated,
          initialUserId: _ownerA,
        );
        final session = AuthSessionController(authRepo);
        await session.start();
        addTearDown(() async {
          session.dispose();
          await authRepo.changes.close();
        });

        final stepsRepo = FakeDailyStepsRepository()
          ..recordReadFailure = DailyStepsFailureKind.unavailable
          ..goalReadFailure = DailyStepsFailureKind.unavailable;

        await tester.pumpWidget(
          _wrapPage(
            repository: stepsRepo,
            sessionController: session,
            checkpointStore: checkpointStore,
            syncQueueStore: syncQueueStore,
            activityStore: activityStore,
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('daily_steps_offline_banner')),
          findsOneWidget,
        );
        expect(_textOf(tester, const Key('daily_steps_count')), '3,200');

        // Go back online and retry: remote data replaces local fallback and clears banner.
        stepsRepo
          ..recordReadFailure = null
          ..goalReadFailure = null
          ..goal = _goal(10000)
          ..records[formatStepsDate(_today())] = _record(
            count: 6800,
            date: _today(),
            owner: _ownerA,
            updatedAt: DateTime.utc(2026, 12, 31, 11),
          );
        await tester.tap(find.byKey(const Key('retry_daily_steps')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('daily_steps_offline_banner')),
          findsNothing,
        );
        expect(_textOf(tester, const Key('daily_steps_count')), '6,800');
        expect(
          _textOf(tester, const Key('daily_steps_goal')),
          'Daily goal · 10,000 steps',
        );
      },
    );

    testWidgets(
      'preserves previously displayed same-owner data on transient refresh failure and allows newer local device steps',
      (tester) async {
        final kv = _MemKv();
        final checkpointStore = LocalStepCheckpointStore(store: kv);
        final syncQueueStore = LocalStepSyncQueueStore(store: kv);
        final activityStore = LocalDailyStepActivityStore(store: kv);
        final onlineTime = DateTime.utc(2026, 12, 31, 8);

        final authRepo = FakeAuthRepository(
          initialStatus: AuthSessionStatus.authenticated,
          initialUserId: _ownerA,
        );
        final session = AuthSessionController(authRepo);
        await session.start();
        addTearDown(() async {
          session.dispose();
          await authRepo.changes.close();
        });

        final stepsRepo = FakeDailyStepsRepository()
          ..goal = _goal(10000)
          ..records[formatStepsDate(_today())] = _record(
            count: 4000,
            date: _today(),
            owner: _ownerA,
            source: StepRecordingSource.device,
            updatedAt: onlineTime,
          );

        await tester.pumpWidget(
          _wrapPage(
            repository: stepsRepo,
            sessionController: session,
            checkpointStore: checkpointStore,
            syncQueueStore: syncQueueStore,
            activityStore: activityStore,
          ),
        );
        await tester.pumpAndSettle();
        expect(_textOf(tester, const Key('daily_steps_count')), '4,000');

        // Go offline after recording newer local steps in checkpoint store.
        await checkpointStore.save(
          _checkpoint(
            owner: _ownerA,
            date: _today(),
            steps: 5100,
            updatedAt: onlineTime.add(const Duration(minutes: 45)),
          ),
        );
        stepsRepo
          ..recordReadFailure = DailyStepsFailureKind.unavailable
          ..goalReadFailure = DailyStepsFailureKind.unavailable;
        await tester.tap(find.byKey(const Key('refresh_daily_steps')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('daily_steps_error')), findsNothing);
        expect(
          find.byKey(const Key('daily_steps_offline_banner')),
          findsOneWidget,
        );
        expect(_textOf(tester, const Key('daily_steps_count')), '5,100');
        expect(
          _textOf(tester, const Key('daily_steps_goal')),
          'Daily goal · 10,000 steps',
        );
      },
    );

    testWidgets(
      'isolates local data across owner switch and sign-out and fails closed on non-transient errors',
      (tester) async {
        final kv = _MemKv();
        final checkpointStore = LocalStepCheckpointStore(store: kv);
        final syncQueueStore = LocalStepSyncQueueStore(store: kv);
        final activityStore = LocalDailyStepActivityStore(store: kv);

        await checkpointStore.save(
          _checkpoint(
            owner: _ownerA,
            date: _today(),
            steps: 6200,
            updatedAt: DateTime.utc(2026, 12, 31, 9),
          ),
        );
        await activityStore.save(
          _activity(
            owner: _ownerA,
            date: _today(),
            morningSteps: 2000,
            durationMinutes: 20,
            updatedAt: DateTime.utc(2026, 12, 31, 9),
          ),
        );

        final authRepo = FakeAuthRepository(
          initialStatus: AuthSessionStatus.authenticated,
          initialUserId: _ownerA,
        );
        final session = AuthSessionController(authRepo);
        await session.start();
        addTearDown(() async {
          session.dispose();
          await authRepo.changes.close();
        });

        final stepsRepo = FakeDailyStepsRepository()
          ..recordReadFailure = DailyStepsFailureKind.unavailable
          ..goalReadFailure = DailyStepsFailureKind.unavailable;

        await tester.pumpWidget(
          _wrapPage(
            repository: stepsRepo,
            sessionController: session,
            checkpointStore: checkpointStore,
            syncQueueStore: syncQueueStore,
            activityStore: activityStore,
          ),
        );
        await tester.pumpAndSettle();
        expect(_textOf(tester, const Key('daily_steps_count')), '6,200');

        // Switching to Owner B (who has no local data) offline must never leak Owner A.
        authRepo.emitSession(AuthSessionStatus.authenticated, userId: _ownerB);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('daily_steps_error')), findsOneWidget);
        expect(find.text('6,200'), findsNothing);
        expect(find.text('20m'), findsNothing);

        // Non-transient permission failure for Owner A must fail closed even with local data.
        stepsRepo.recordReadFailure = DailyStepsFailureKind.permissionDenied;
        authRepo.emitSession(AuthSessionStatus.authenticated, userId: _ownerA);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('daily_steps_error')), findsOneWidget);
        expect(find.text('6,200'), findsNothing);

        // Sign-out clears everything immediately.
        authRepo.emitSession(AuthSessionStatus.unauthenticated, userId: null);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('daily_steps_error')), findsOneWidget);
        expect(
          find.text('Sign in again to view your daily steps.'),
          findsOneWidget,
        );
        expect(find.text('6,200'), findsNothing);
      },
    );

    testWidgets(
      'preserves offline local fallback steps when auth stream enters unavailable with retained identity and clears on unauthenticated',
      (tester) async {
        final kv = _MemKv();
        final checkpointStore = LocalStepCheckpointStore(store: kv);
        final syncQueueStore = LocalStepSyncQueueStore(store: kv);
        final activityStore = LocalDailyStepActivityStore(store: kv);

        await checkpointStore.save(
          _checkpoint(
            owner: _ownerA,
            date: _today(),
            steps: 5800,
            updatedAt: DateTime.utc(2026, 12, 31, 10),
          ),
        );

        final authRepo = FakeAuthRepository(
          initialStatus: AuthSessionStatus.authenticated,
          initialUserId: _ownerA,
        );
        final session = AuthSessionController(authRepo);
        await session.start();
        addTearDown(() async {
          session.dispose();
          await authRepo.changes.close();
        });

        final stepsRepo = FakeDailyStepsRepository()
          ..recordReadFailure = DailyStepsFailureKind.unavailable
          ..goalReadFailure = DailyStepsFailureKind.unavailable;

        await tester.pumpWidget(
          _wrapPage(
            repository: stepsRepo,
            sessionController: session,
            checkpointStore: checkpointStore,
            syncQueueStore: syncQueueStore,
            activityStore: activityStore,
          ),
        );
        await tester.pumpAndSettle();
        expect(_textOf(tester, const Key('daily_steps_count')), '5,800');

        // Transient auth stream error keeps userId while setting status=unavailable.
        authRepo.changes.addError(StateError('offline auth stream'));
        await tester.pumpAndSettle();
        expect(session.status, AuthSessionStatus.unavailable);
        expect(find.byKey(const Key('daily_steps_error')), findsNothing);
        expect(_textOf(tester, const Key('daily_steps_count')), '5,800');

        // Genuine sign-out clears state cleanly.
        authRepo.emitSession(AuthSessionStatus.unauthenticated, userId: null);
        await tester.pumpAndSettle();
        expect(find.text('5,800'), findsNothing);
        expect(
          find.text('Sign in again to view your daily steps.'),
          findsOneWidget,
        );
      },
    );
  });
}
