import 'dart:async';

import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/auth/presentation/auth_repository_scope.dart';
import 'package:fittrack/features/home/domain/home_dashboard.dart';
import 'package:fittrack/features/home/domain/home_dashboard_repository.dart';
import 'package:fittrack/features/home/presentation/home_page.dart';
import 'package:fittrack/features/profile/domain/fitness_profile.dart';
import 'package:fittrack/features/profile/domain/personal_profile.dart';
import 'package:fittrack/features/profile/domain/profile_values.dart';
import 'package:fittrack/features/profile/presentation/profile_repository_scope.dart';
import 'package:fittrack/features/steps/data/local_daily_step_activity_store.dart';
import 'package:fittrack/features/steps/data/local_step_checkpoint_store.dart';
import 'package:fittrack/features/steps/data/local_step_sync_queue_store.dart';
import 'package:fittrack/features/steps/domain/daily_step_activity.dart';
import 'package:fittrack/features/steps/domain/daily_step_checkpoint.dart';
import 'package:fittrack/features/steps/domain/daily_step_record.dart';
import 'package:fittrack/features/steps/domain/daily_steps_values.dart';
import 'package:fittrack/features/steps/domain/pending_step_sync_batch.dart';
import 'package:fittrack/features/steps/domain/step_goal.dart';
import 'package:fittrack/features/steps/domain/step_tracking_models.dart';
import 'package:fittrack/features/steps/presentation/automatic_step_tracker_controller.dart';
import 'package:fittrack/features/steps/presentation/automatic_step_tracker_scope.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../fakes/fake_auth_repository.dart';
import '../../../fakes/fake_profile_repositories.dart';
import '../../steps/support/fake_daily_steps_repository.dart';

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

class _FakeTracker extends ChangeNotifier
    implements AutomaticStepTrackerController {
  _FakeTracker(this._snapshot);

  AutomaticStepTrackingSnapshot _snapshot;

  @override
  AutomaticStepTrackingSnapshot get snapshot => _snapshot;

  void emit(AutomaticStepTrackingSnapshot next) {
    _snapshot = next;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ThrowingHomeDashboardRepository implements HomeDashboardRepository {
  _ThrowingHomeDashboardRepository({
    required this.currentOwner,
    this.authenticatedUserChanges,
  });

  final String? Function() currentOwner;
  @override
  final Stream<String?>? authenticatedUserChanges;

  bool shouldThrow = true;
  HomeDashboardLoadResult? nextResult;

  @override
  String? currentUserId() => currentOwner();

  @override
  Future<HomeDashboardLoadResult> loadDaily(DateTime selectedDate) async {
    if (shouldThrow) {
      throw StateError('Simulated offline failure');
    }
    return nextResult ??
        const HomeDashboardLoadFailure(
          HomeDashboardLoadFailureReason.unexpected,
        );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

DailyStepCheckpoint _checkpoint({
  required String owner,
  required DateTime date,
  required int steps,
  required DateTime updatedAt,
  bool pendingSync = true,
  int? lastSyncedSteps,
  DateTime? lastSyncedUpdatedAt,
  bool isManualBaseline = false,
}) => DailyStepCheckpoint(
  ownerUserId: owner,
  calendarDate: date,
  accumulatedSteps: steps,
  sensorKind: StepSensorKind.stepCounter,
  updatedAt: updatedAt,
  pendingSync: pendingSync,
  lastSyncedSteps: lastSyncedSteps,
  lastSyncedUpdatedAt: lastSyncedUpdatedAt,
  isManualBaseline: isManualBaseline,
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
  required DateTime updatedAt,
}) {
  final hours = List<int>.filled(DailyStepActivity.hoursInDay, 0);
  hours[8] = morningSteps;
  return DailyStepActivity(
    ownerUserId: owner,
    calendarDate: date,
    hourlySteps: hours,
    estimatedActiveDurationMs: const Duration(minutes: 25).inMilliseconds,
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
  final ts = (updatedAt ?? DateTime.utc(2026, 12, 31, 8)).toUtc();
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

Widget _wrapHome({
  required HomeDashboardRepository dashboardRepository,
  required LocalStepCheckpointStore checkpointStore,
  required LocalStepSyncQueueStore syncQueueStore,
  AuthSessionController? sessionController,
  FakeProfileRepositories? profileRepositories,
  AutomaticStepTrackerController? tracker,
  DateTime Function()? clock,
}) {
  Widget child = Scaffold(
    body: HomePage(
      dashboardRepository: dashboardRepository,
      checkpointStore: checkpointStore,
      syncQueueStore: syncQueueStore,
      trackingController: tracker,
      clock: clock ?? _today,
    ),
  );
  if (tracker != null) {
    child = AutomaticStepTrackerScope(controller: tracker, child: child);
  }
  if (profileRepositories != null) {
    child = ProfileRepositoryScope(
      repositories: profileRepositories.bundle,
      child: child,
    );
  }
  if (sessionController != null) {
    child = AuthRepositoryScope(
      repository: null,
      sessionController: sessionController,
      child: child,
    );
  }
  return FitTrackMotionScope(
    config: const FitTrackMotionConfig(reducedMotion: true),
    child: MaterialApp(
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      home: child,
    ),
  );
}

String? _textOf(WidgetTester tester, Key key) =>
    tester.widget<Text>(find.byKey(key)).data;

void main() {
  group('HomePage steps offline fallback', () {
    testWidgets(
      'restores today steps from checkpoint store when remote steps fail transiently without showing full-screen error',
      (tester) async {
        final kv = _MemKv();
        final checkpointStore = LocalStepCheckpointStore(store: kv);
        final syncQueueStore = LocalStepSyncQueueStore(store: kv);
        final updatedAt = DateTime.utc(2026, 12, 31, 9, 30);

        await checkpointStore.save(
          _checkpoint(
            owner: _ownerA,
            date: _today(),
            steps: 5400,
            updatedAt: updatedAt,
          ),
        );

        final stepsRepo = FakeDailyStepsRepository()
          ..recordReadFailure = DailyStepsFailureKind.unavailable
          ..goalReadFailure = DailyStepsFailureKind.unavailable;
        final dashboardRepo = HomeDashboardRepository(
          currentUserId: () => _ownerA,
          steps: stepsRepo,
          clock: _today,
        );
        addTearDown(dashboardRepo.dispose);

        await tester.pumpWidget(
          _wrapHome(
            dashboardRepository: dashboardRepo,
            checkpointStore: checkpointStore,
            syncQueueStore: syncQueueStore,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('home_dashboard_retry')), findsNothing);
        expect(find.text('5,400 steps'), findsOneWidget);
        expect(
          _textOf(tester, const Key('home_steps_source_label')),
          'Device recorded',
        );
        expect(
          find.byKey(const Key('home_steps_partial_notice')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'restores today steps from checkpoint store when loadDaily throws an unexpected error',
      (tester) async {
        final kv = _MemKv();
        final checkpointStore = LocalStepCheckpointStore(store: kv);
        final syncQueueStore = LocalStepSyncQueueStore(store: kv);

        await checkpointStore.save(
          _checkpoint(
            owner: _ownerA,
            date: _today(),
            steps: 3850,
            updatedAt: DateTime.utc(2026, 12, 31, 10),
          ),
        );

        final throwingRepo = _ThrowingHomeDashboardRepository(
          currentOwner: () => _ownerA,
        );

        await tester.pumpWidget(
          _wrapHome(
            dashboardRepository: throwingRepo,
            checkpointStore: checkpointStore,
            syncQueueStore: syncQueueStore,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('home_dashboard_retry')), findsNothing);
        expect(find.text('3,850 steps'), findsOneWidget);
        expect(
          find.byKey(const Key('home_steps_partial_notice')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'restores today steps from pending sync queue when no checkpoint exists',
      (tester) async {
        final kv = _MemKv();
        final checkpointStore = LocalStepCheckpointStore(store: kv);
        final syncQueueStore = LocalStepSyncQueueStore(store: kv);

        await syncQueueStore.enqueueOrCoalesce(
          batch: _batch(
            owner: _ownerA,
            date: _today(),
            targetSteps: 6150,
            updatedAt: DateTime.utc(2026, 12, 31, 11),
          ),
        );

        final stepsRepo = FakeDailyStepsRepository()
          ..recordReadFailure = DailyStepsFailureKind.unavailable
          ..goalReadFailure = DailyStepsFailureKind.unavailable;
        final dashboardRepo = HomeDashboardRepository(
          currentUserId: () => _ownerA,
          steps: stepsRepo,
          clock: _today,
        );
        addTearDown(dashboardRepo.dispose);

        await tester.pumpWidget(
          _wrapHome(
            dashboardRepository: dashboardRepo,
            checkpointStore: checkpointStore,
            syncQueueStore: syncQueueStore,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('6,150 steps'), findsOneWidget);
        expect(
          find.byKey(const Key('home_steps_partial_notice')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'selects the fresher total between checkpoint and pending sync queue without double-counting and applies deterministic tie-breaking',
      (tester) async {
        final kv = _MemKv();
        final checkpointStore = LocalStepCheckpointStore(store: kv);
        final syncQueueStore = LocalStepSyncQueueStore(store: kv);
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

        final stepsRepo = FakeDailyStepsRepository()
          ..recordReadFailure = DailyStepsFailureKind.unexpected
          ..goalReadFailure = DailyStepsFailureKind.unexpected;
        final dashboardRepo = HomeDashboardRepository(
          currentUserId: () => _ownerA,
          steps: stepsRepo,
          clock: _today,
        );
        addTearDown(dashboardRepo.dispose);

        await tester.pumpWidget(
          _wrapHome(
            dashboardRepository: dashboardRepo,
            checkpointStore: checkpointStore,
            syncQueueStore: syncQueueStore,
          ),
        );
        await tester.pumpAndSettle();

        // Must select fresher batch (4,200), never 3,000 + 4,200 = 7,200.
        expect(find.text('4,200 steps'), findsOneWidget);
        expect(find.text('7,200 steps'), findsNothing);

        // Equal timestamps with larger batch prefers batch (4,800 >= 4,500).
        await checkpointStore.save(
          _checkpoint(
            owner: _ownerA,
            date: _today(),
            steps: 4500,
            updatedAt: t2,
          ),
        );
        await syncQueueStore.saveAll(
          ownerUserId: _ownerA,
          batches: [
            _batch(
              owner: _ownerA,
              date: _today(),
              targetSteps: 4800,
              updatedAt: t2,
            ),
          ],
        );
        await tester.tap(find.byKey(const Key('home_dashboard_refresh')));
        await tester.pumpAndSettle();

        expect(find.text('4,800 steps'), findsOneWidget);
        expect(find.text('9,300 steps'), findsNothing);
      },
    );

    testWidgets(
      'prefers newer checkpoint over older queue batch and tie-breaks equal timestamps by higher batch or checkpoint',
      (tester) async {
        final kv = _MemKv();
        final checkpointStore = LocalStepCheckpointStore(store: kv);
        final syncQueueStore = LocalStepSyncQueueStore(store: kv);
        final t1 = DateTime.utc(2026, 12, 31, 9);
        final t2 = DateTime.utc(2026, 12, 31, 9, 45);

        await checkpointStore.save(
          _checkpoint(
            owner: _ownerA,
            date: _today(),
            steps: 5600,
            updatedAt: t2,
          ),
        );
        await syncQueueStore.enqueueOrCoalesce(
          batch: _batch(
            owner: _ownerA,
            date: _today(),
            targetSteps: 4100,
            updatedAt: t1,
          ),
        );

        final stepsRepo = FakeDailyStepsRepository()
          ..recordReadFailure = DailyStepsFailureKind.unavailable
          ..goalReadFailure = DailyStepsFailureKind.unavailable;
        final dashboardRepo = HomeDashboardRepository(
          currentUserId: () => _ownerA,
          steps: stepsRepo,
          clock: _today,
        );
        addTearDown(dashboardRepo.dispose);

        await tester.pumpWidget(
          _wrapHome(
            dashboardRepository: dashboardRepo,
            checkpointStore: checkpointStore,
            syncQueueStore: syncQueueStore,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('5,600 steps'), findsOneWidget);
        expect(find.text('9,700 steps'), findsNothing);

        // Equal timestamps where batch >= checkpoint selects batch.
        await syncQueueStore.saveAll(
          ownerUserId: _ownerA,
          batches: [
            _batch(
              owner: _ownerA,
              date: _today(),
              targetSteps: 5900,
              updatedAt: t2,
            ),
          ],
        );
        await tester.tap(find.byKey(const Key('home_dashboard_refresh')));
        await tester.pumpAndSettle();
        expect(find.text('5,900 steps'), findsOneWidget);

        // Equal timestamps where checkpoint > batch selects checkpoint.
        await checkpointStore.save(
          _checkpoint(
            owner: _ownerA,
            date: _today(),
            steps: 6400,
            updatedAt: t2,
          ),
        );
        await tester.tap(find.byKey(const Key('home_dashboard_refresh')));
        await tester.pumpAndSettle();
        expect(find.text('6,400 steps'), findsOneWidget);
      },
    );

    testWidgets(
      'rejects yesterday local records, foreign-owner local records, idle zero checkpoints, and activity-only data',
      (tester) async {
        final kv = _MemKv();
        final checkpointStore = LocalStepCheckpointStore(store: kv);
        final syncQueueStore = LocalStepSyncQueueStore(store: kv);
        final activityStore = LocalDailyStepActivityStore(store: kv);
        final yesterdayTs = DateTime.utc(2026, 12, 30, 21);

        // Yesterday data for Owner A, today data for Owner B, activity-only for Owner A.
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
        await checkpointStore.save(
          _checkpoint(
            owner: _ownerB,
            date: _today(),
            steps: 7777,
            updatedAt: DateTime.utc(2026, 12, 31, 10),
          ),
        );
        await syncQueueStore.enqueueOrCoalesce(
          batch: _batch(
            owner: _ownerB,
            date: _today(),
            targetSteps: 7888,
            updatedAt: DateTime.utc(2026, 12, 31, 10),
          ),
        );
        await activityStore.save(
          _activity(
            owner: _ownerA,
            date: _today(),
            morningSteps: 2100,
            updatedAt: DateTime.utc(2026, 12, 31, 10),
          ),
        );

        final stepsRepo = FakeDailyStepsRepository()
          ..recordReadFailure = DailyStepsFailureKind.unavailable
          ..goalReadFailure = DailyStepsFailureKind.unavailable;
        final dashboardRepo = HomeDashboardRepository(
          currentUserId: () => _ownerA,
          steps: stepsRepo,
          clock: _today,
        );
        addTearDown(dashboardRepo.dispose);

        await tester.pumpWidget(
          _wrapHome(
            dashboardRepository: dashboardRepo,
            checkpointStore: checkpointStore,
            syncQueueStore: syncQueueStore,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Temporarily unavailable'), findsWidgets);
        expect(find.text('8,500 steps'), findsNothing);
        expect(find.text('9,100 steps'), findsNothing);
        expect(find.text('7,777 steps'), findsNothing);
        expect(find.text('7,888 steps'), findsNothing);
        expect(find.text('2,100 steps'), findsNothing);

        // Idle 0-step checkpoint without pendingSync, lastSyncedSteps, or manual baseline is not usable.
        await checkpointStore.save(
          _checkpoint(
            owner: _ownerA,
            date: _today(),
            steps: 0,
            updatedAt: DateTime.utc(2026, 12, 31, 10),
            pendingSync: false,
            lastSyncedSteps: null,
            isManualBaseline: false,
          ),
        );
        await tester.tap(find.byKey(const Key('home_dashboard_refresh')));
        await tester.pumpAndSettle();

        expect(find.text('0 steps'), findsNothing);
        expect(find.text('Temporarily unavailable'), findsWidgets);
      },
    );

    testWidgets(
      'preserves previously loaded same-owner steps and goal on transient failure, prefers newer local device steps, and keeps newer remote or manual records',
      (tester) async {
        final kv = _MemKv();
        final checkpointStore = LocalStepCheckpointStore(store: kv);
        final syncQueueStore = LocalStepSyncQueueStore(store: kv);
        final onlineTime = DateTime.utc(2026, 12, 31, 9);

        final profileRepos = FakeProfileRepositories(
          existingProfile: const PersonalProfile(
            userId: _ownerA,
            preferredMeasurementUnit: MeasurementSystem.metric,
            heightCm: 170,
          ),
          existingFitnessProfile: const FitnessProfile(
            userId: _ownerA,
            preferredWeightUnit: WeightUnit.kg,
            currentWeightKg: 70,
          ),
        );
        profileRepos.profile.ownerUserId = _ownerA;
        profileRepos.fitness.ownerUserId = _ownerA;

        final stepsRepo = FakeDailyStepsRepository()
          ..goal = _goal(10000)
          ..records[formatStepsDate(_today())] = _record(
            count: 4000,
            date: _today(),
            owner: _ownerA,
            source: StepRecordingSource.device,
            updatedAt: onlineTime,
          );
        final dashboardRepo = HomeDashboardRepository(
          currentUserId: () => _ownerA,
          steps: stepsRepo,
          clock: _today,
        );
        addTearDown(dashboardRepo.dispose);

        await tester.pumpWidget(
          _wrapHome(
            dashboardRepository: dashboardRepo,
            checkpointStore: checkpointStore,
            syncQueueStore: syncQueueStore,
            profileRepositories: profileRepos,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('4,000 steps'), findsOneWidget);
        expect(find.text('4,000 steps of 10,000 steps'), findsOneWidget);
        expect(
          find.byKey(const Key('home_steps_partial_notice')),
          findsNothing,
        );

        // Stale local checkpoint must NOT overwrite fresher remote device record.
        await checkpointStore.save(
          _checkpoint(
            owner: _ownerA,
            date: _today(),
            steps: 2500,
            updatedAt: onlineTime.subtract(const Duration(minutes: 20)),
          ),
        );
        stepsRepo
          ..recordReadFailure = DailyStepsFailureKind.unavailable
          ..goalReadFailure = DailyStepsFailureKind.unavailable;
        await tester.tap(find.byKey(const Key('home_dashboard_refresh')));
        await tester.pumpAndSettle();

        expect(find.text('4,000 steps'), findsOneWidget);
        expect(find.text('4,000 steps of 10,000 steps'), findsOneWidget);
        expect(find.text('6,000 steps remaining'), findsOneWidget);
        expect(
          find.byKey(const Key('home_overview_steps_estimate')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('home_steps_partial_notice')),
          findsOneWidget,
        );

        // Newer local device checkpoint DOES update displayed steps while preserving goal.
        await checkpointStore.save(
          _checkpoint(
            owner: _ownerA,
            date: _today(),
            steps: 6500,
            updatedAt: onlineTime.add(const Duration(minutes: 30)),
          ),
        );
        await tester.tap(find.byKey(const Key('home_dashboard_refresh')));
        await tester.pumpAndSettle();

        expect(find.text('6,500 steps'), findsOneWidget);
        expect(find.text('6,500 steps of 10,000 steps'), findsOneWidget);
        expect(find.text('3,500 steps remaining'), findsOneWidget);

        // Online manual record is never overwritten by a later local device checkpoint.
        stepsRepo
          ..recordReadFailure = null
          ..goalReadFailure = null
          ..records[formatStepsDate(_today())] = _record(
            count: 8000,
            date: _today(),
            owner: _ownerA,
            source: StepRecordingSource.manual,
            updatedAt: onlineTime.add(const Duration(minutes: 40)),
          );
        await tester.tap(find.byKey(const Key('home_dashboard_refresh')));
        await tester.pumpAndSettle();
        expect(find.text('8,000 steps'), findsOneWidget);
        expect(
          find.byKey(const Key('home_steps_partial_notice')),
          findsNothing,
        );

        await checkpointStore.save(
          _checkpoint(
            owner: _ownerA,
            date: _today(),
            steps: 9000,
            updatedAt: onlineTime.add(const Duration(hours: 1)),
          ),
        );
        stepsRepo
          ..recordReadFailure = DailyStepsFailureKind.unavailable
          ..goalReadFailure = DailyStepsFailureKind.unavailable;
        await tester.tap(find.byKey(const Key('home_dashboard_refresh')));
        await tester.pumpAndSettle();

        expect(find.text('8,000 steps'), findsOneWidget);
        expect(find.text('9,000 steps'), findsNothing);
        expect(
          _textOf(tester, const Key('home_steps_source_label')),
          'Manual entry',
        );
      },
    );

    testWidgets(
      'remote success overrides local fallback and clears offline/partial indicator even when remote record is null or lower',
      (tester) async {
        final kv = _MemKv();
        final checkpointStore = LocalStepCheckpointStore(store: kv);
        final syncQueueStore = LocalStepSyncQueueStore(store: kv);

        await checkpointStore.save(
          _checkpoint(
            owner: _ownerA,
            date: _today(),
            steps: 4400,
            updatedAt: DateTime.utc(2026, 12, 31, 9),
          ),
        );

        final stepsRepo = FakeDailyStepsRepository()
          ..recordReadFailure = DailyStepsFailureKind.unavailable
          ..goalReadFailure = DailyStepsFailureKind.unavailable;
        final dashboardRepo = HomeDashboardRepository(
          currentUserId: () => _ownerA,
          steps: stepsRepo,
          clock: _today,
        );
        addTearDown(dashboardRepo.dispose);

        await tester.pumpWidget(
          _wrapHome(
            dashboardRepository: dashboardRepo,
            checkpointStore: checkpointStore,
            syncQueueStore: syncQueueStore,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('4,400 steps'), findsOneWidget);
        expect(
          find.byKey(const Key('home_steps_partial_notice')),
          findsOneWidget,
        );

        // Remote succeeds authoritatively with updated count and goal.
        stepsRepo
          ..recordReadFailure = null
          ..goalReadFailure = null
          ..goal = _goal(10000)
          ..records[formatStepsDate(_today())] = _record(
            count: 7200,
            date: _today(),
            owner: _ownerA,
            updatedAt: DateTime.utc(2026, 12, 31, 12),
          );
        await tester.tap(find.byKey(const Key('home_dashboard_refresh')));
        await tester.pumpAndSettle();

        expect(find.text('7,200 steps'), findsOneWidget);
        expect(find.text('7,200 steps of 10,000 steps'), findsOneWidget);
        expect(
          find.byKey(const Key('home_steps_partial_notice')),
          findsNothing,
        );

        // Remote succeeds authoritatively with null record -> must NOT re-inject local checkpoint.
        stepsRepo.records.remove(formatStepsDate(_today()));
        await tester.tap(find.byKey(const Key('home_dashboard_refresh')));
        await tester.pumpAndSettle();

        expect(find.text('Not recorded'), findsWidgets);
        expect(find.text('4,400 steps'), findsNothing);
        expect(
          find.byKey(const Key('home_steps_partial_notice')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'live step tracking updates offline restored total when newer and never lets older live snapshots overwrite fresher local data',
      (tester) async {
        final kv = _MemKv();
        final checkpointStore = LocalStepCheckpointStore(store: kv);
        final syncQueueStore = LocalStepSyncQueueStore(store: kv);
        final batchTime = DateTime.utc(2026, 12, 31, 10);
        final syncedAt = DateTime.utc(2026, 12, 31, 9);

        await syncQueueStore.enqueueOrCoalesce(
          batch: _batch(
            owner: _ownerA,
            date: _today(),
            targetSteps: 5200,
            updatedAt: batchTime,
          ),
        );

        final tracker = _FakeTracker(
          AutomaticStepTrackingSnapshot(
            ownerUserId: _ownerA,
            activeDate: stepsCalendarDate(_today()),
            initialized: true,
            isEnabled: true,
            isListening: true,
            permissionState: StepPermissionState.granted,
            status: StepTrackingStatus.listening,
            todaySteps: 4100,
            checkpointUpdatedAt: batchTime.subtract(const Duration(minutes: 15)),
            lastSyncedUpdatedAt: syncedAt,
          ),
        );
        addTearDown(tracker.dispose);

        final stepsRepo = FakeDailyStepsRepository()
          ..recordReadFailure = DailyStepsFailureKind.unavailable
          ..goalReadFailure = DailyStepsFailureKind.unavailable;
        final dashboardRepo = HomeDashboardRepository(
          currentUserId: () => _ownerA,
          steps: stepsRepo,
          clock: _today,
        );
        addTearDown(dashboardRepo.dispose);

        await tester.pumpWidget(
          _wrapHome(
            dashboardRepository: dashboardRepo,
            checkpointStore: checkpointStore,
            syncQueueStore: syncQueueStore,
            tracker: tracker,
          ),
        );
        await tester.pumpAndSettle();

        // Older live snapshot (4,100) must not overwrite fresher batch (5,200).
        expect(find.text('5,200 steps'), findsOneWidget);
        expect(find.text('4,100 steps'), findsNothing);

        // Newer live increment (5,750) updates displayed count even though batchTime > syncedAt.
        tracker.emit(
          AutomaticStepTrackingSnapshot(
            ownerUserId: _ownerA,
            activeDate: stepsCalendarDate(_today()),
            initialized: true,
            isEnabled: true,
            isListening: true,
            permissionState: StepPermissionState.granted,
            status: StepTrackingStatus.listening,
            todaySteps: 5750,
            checkpointUpdatedAt: batchTime.add(const Duration(minutes: 5)),
            lastSyncedUpdatedAt: syncedAt,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('5,750 steps'), findsOneWidget);
      },
    );

    testWidgets(
      'fails closed on authoritative failures and isolates local data across owner switch and sign-out',
      (tester) async {
        final kv = _MemKv();
        final checkpointStore = LocalStepCheckpointStore(store: kv);
        final syncQueueStore = LocalStepSyncQueueStore(store: kv);

        await checkpointStore.save(
          _checkpoint(
            owner: _ownerA,
            date: _today(),
            steps: 6300,
            updatedAt: DateTime.utc(2026, 12, 31, 10),
          ),
        );

        String? activeOwner = _ownerA;
        final ownerStream = StreamController<String?>.broadcast();
        addTearDown(ownerStream.close);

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
        final dashboardRepo = HomeDashboardRepository(
          currentUserId: () => activeOwner,
          authenticatedUserChanges: ownerStream.stream,
          steps: stepsRepo,
          clock: _today,
        );
        addTearDown(dashboardRepo.dispose);

        await tester.pumpWidget(
          _wrapHome(
            dashboardRepository: dashboardRepo,
            checkpointStore: checkpointStore,
            syncQueueStore: syncQueueStore,
            sessionController: session,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('6,300 steps'), findsOneWidget);

        // Permission denied / ownership mismatch fail closed even when local checkpoint exists.
        stepsRepo.recordReadFailure = DailyStepsFailureKind.permissionDenied;
        await tester.tap(find.byKey(const Key('home_dashboard_refresh')));
        await tester.pumpAndSettle();
        expect(find.text('6,300 steps'), findsNothing);
        expect(find.text('Access unavailable'), findsWidgets);

        stepsRepo.recordReadFailure = DailyStepsFailureKind.ownershipMismatch;
        await tester.tap(find.byKey(const Key('home_dashboard_refresh')));
        await tester.pumpAndSettle();
        expect(find.text('6,300 steps'), findsNothing);
        expect(find.text('Data unavailable'), findsWidgets);

        // Switch back to transient failure for Owner B (who has no local data).
        stepsRepo.recordReadFailure = DailyStepsFailureKind.unavailable;
        activeOwner = _ownerB;
        authRepo.emitSession(AuthSessionStatus.authenticated, userId: _ownerB);
        ownerStream.add(_ownerB);
        await tester.pumpAndSettle();
        expect(find.text('6,300 steps'), findsNothing);
        expect(find.text('Temporarily unavailable'), findsWidgets);

        // Sign out while Owner A had data clears Home completely and never leaks local data.
        activeOwner = _ownerA;
        authRepo.emitSession(AuthSessionStatus.authenticated, userId: _ownerA);
        ownerStream.add(_ownerA);
        await tester.pumpAndSettle();
        expect(find.text('6,300 steps'), findsOneWidget);

        activeOwner = null;
        authRepo.emitSession(AuthSessionStatus.unauthenticated, userId: null);
        ownerStream.add(null);
        await tester.pumpAndSettle();

        expect(find.text('6,300 steps'), findsNothing);
      },
    );
  });
}
