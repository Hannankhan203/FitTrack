import 'dart:async';

import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/auth/presentation/auth_repository_scope.dart';
import 'package:fittrack/features/home/domain/home_dashboard_repository.dart';
import 'package:fittrack/features/home/presentation/home_page.dart';
import 'package:fittrack/features/steps/data/automatic_step_sync_coordinator.dart';
import 'package:fittrack/features/steps/data/local_step_checkpoint_store.dart';
import 'package:fittrack/features/steps/data/local_step_tracking_preferences_store.dart';
import 'package:fittrack/features/steps/domain/daily_step_checkpoint.dart';
import 'package:fittrack/features/steps/domain/daily_step_record.dart';
import 'package:fittrack/features/steps/domain/daily_steps_repository.dart';
import 'package:fittrack/features/steps/domain/daily_steps_values.dart';
import 'package:fittrack/features/steps/domain/step_sensor_source.dart';
import 'package:fittrack/features/steps/domain/step_tracking_models.dart';
import 'package:fittrack/features/steps/presentation/automatic_step_tracker_controller.dart';
import 'package:fittrack/features/steps/presentation/automatic_step_tracker_scope.dart';
import 'package:fittrack/features/steps/presentation/daily_steps_page.dart';
import 'package:fittrack/features/steps/presentation/daily_steps_record_form_page.dart';
import 'package:fittrack/features/steps/presentation/step_record_details_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../fakes/fake_auth_repository.dart';
import '../support/fake_daily_steps_repository.dart';
import '../support/pump_until_complete.dart';

const _owner = fakeStepsOwner;
const _otherOwner = '123e4567-e89b-42d3-a456-426614174088';

class _MemCheckpointKv implements StepCheckpointKeyValueStore {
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

class _MemPrefsKv implements StepTrackingPreferenceKeyValueStore {
  final Map<String, Object> values = <String, Object>{};
  @override
  Future<Object?> read(String key) async => values[key];
  @override
  Future<bool> writeBool(String key, bool value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    values.remove(key);
    return true;
  }
}

class _FakeSensorSource implements StepSensorSource {
  final StreamController<StepSensorReading> _stream =
      StreamController<StepSensorReading>.broadcast();

  StepSensorCapabilities capabilities = const StepSensorCapabilities(
    isSupported: true,
    hasStepCounter: true,
    hasStepDetector: false,
    preferredSensor: StepSensorKind.stepCounter,
  );
  StepPermissionState permission = StepPermissionState.granted;

  @override
  Future<StepSensorCapabilities> getCapabilities() async => capabilities;

  @override
  Future<StepPermissionState> checkPermission() async => permission;

  @override
  Future<StepPermissionState> requestPermission() async => permission;

  @override
  Future<bool> openAppSettings() async => true;

  @override
  Future<StepSensorStartResult> startListening() async => StepSensorStartResult(
    started: capabilities.isSupported && permission.isAllowed,
    status: !capabilities.isSupported
        ? StepTrackingStatus.unsupported
        : permission.isAllowed
        ? StepTrackingStatus.listening
        : permission == StepPermissionState.permanentlyDenied
        ? StepTrackingStatus.permissionPermanentlyDenied
        : StepTrackingStatus.permissionRequired,
    activeSensor: capabilities.preferredSensor,
    permissionState: permission,
  );

  @override
  Future<void> stopListening() async {}

  @override
  Stream<StepSensorReading> get readings => _stream.stream;

  @override
  Future<BackgroundTrackingStartResult> startBackgroundTracking({
    required String ownerUserId,
    required bool trackingEnabled,
    String? notificationTitle,
    String? notificationBody,
  }) async => const BackgroundTrackingStartResult.unsupported();

  @override
  Future<BackgroundTrackingStopResult> stopBackgroundTracking({
    String? ownerUserId,
    bool forceStop = false,
  }) async => const BackgroundTrackingStopResult.notActive();

  @override
  Future<BackgroundTrackingState> getBackgroundTrackingState() async =>
      const BackgroundTrackingState.inactive();

  @override
  Future<BufferedReadingsDrainResult> drainBufferedReadings({
    required String ownerUserId,
  }) async => BufferedReadingsDrainResult.empty(ownerUserId: ownerUserId);

  @override
  Future<BufferedReadingsAckResult> acknowledgeBufferedReadings({
    required String ownerUserId,
    required int upToSequence,
  }) async => const BufferedReadingsAckResult(
    acknowledged: true,
    status: BufferedReadingsAckStatus.ok,
    acknowledgedCount: 0,
    lastAcknowledgedSequence: 0,
  );

  @override
  Future<BackgroundTrackingStopResult> clearBackgroundOwnerState({
    String? ownerUserId,
    bool forceStop = false,
  }) async => const BackgroundTrackingStopResult.notActive();

  @override
  Future<BackgroundNotificationUpdateResult> updateBackgroundNotification({
    required String ownerUserId,
    required String title,
    required String body,
  }) async => const BackgroundNotificationUpdateResult.notActive();

  @override
  Future<BootRestoreSyncResult> syncBootRestoreState({
    required String ownerUserId,
    required bool trackingEnabled,
    required bool hasPendingPriorDayBlock,
    String? lastKnownStepDate,
  }) async => const BootRestoreSyncResult.unsupported();

  @override
  Future<BootRestoreSyncResult> clearBootRestoreState({
    required String ownerUserId,
  }) async => const BootRestoreSyncResult.unsupported();

  void emit(StepSensorReading reading) => _stream.add(reading);

  Future<void> close() => _stream.close();
}

Widget _wrap({
  required Widget child,
  required AutomaticStepTrackerController controller,
  AuthSessionController? sessionController,
  FakeAuthRepository? authRepository,
}) {
  Widget wrapped = AutomaticStepTrackerScope(
    controller: controller,
    child: MaterialApp(theme: AppTheme.light, home: child),
  );
  if (sessionController != null) {
    wrapped = AuthRepositoryScope(
      repository: authRepository,
      sessionController: sessionController,
      child: wrapped,
    );
  }
  return FitTrackMotionScope(
    config: const FitTrackMotionConfig(reducedMotion: true),
    child: wrapped,
  );
}

DateTime _todayLocal() {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
}

final class _UiTestFixture {
  _UiTestFixture({DateTime? clockNow}) {
    today = _todayLocal();
    final effectiveNow =
        clockNow ?? DateTime(today.year, today.month, today.day, 12, 0);
    sensor = _FakeSensorSource();
    stepsRepo = FakeDailyStepsRepository();
    sync = AutomaticStepSyncCoordinator(
      repository: stepsRepo,
      checkpointStore: LocalStepCheckpointStore(store: _MemCheckpointKv()),
      policy: const AutomaticStepSyncPolicy(
        stepThreshold: 25,
        debounceInterval: Duration(seconds: 30),
      ),
      clock: () => effectiveNow,
    );
    tracker = AutomaticStepTrackerController(
      sensorSource: sensor,
      preferencesStore: LocalStepTrackingPreferencesStore(store: _MemPrefsKv()),
      syncCoordinator: sync,
      clock: () => effectiveNow,
    );
    addTearDown(sensor.close);
    addTearDown(tracker.dispose);
  }

  late final DateTime today;
  late final _FakeSensorSource sensor;
  late final FakeDailyStepsRepository stepsRepo;
  late final AutomaticStepSyncCoordinator sync;
  late final AutomaticStepTrackerController tracker;
}

Future<void> _seedLiveSteps(
  WidgetTester tester,
  _UiTestFixture f, {
  required String ownerUserId,
  required int deltaSteps,
  DateTime? timestamp,
}) async {
  await pumpUntilComplete(
    tester,
    f.tracker.syncWithAuthSession(
      status: AuthSessionStatus.authenticated,
      userId: ownerUserId,
      generation: 1,
    ),
    description: 'seed live steps auth init',
  );
  await pumpUntilComplete(
    tester,
    f.tracker.enable(),
    description: 'seed live steps tracker enable',
  );
  final t0 =
      timestamp ?? DateTime(f.today.year, f.today.month, f.today.day, 12, 0);
  f.sensor.emit(
    StepSensorReading(
      sensorKind: StepSensorKind.stepCounter,
      rawValue: 1000,
      timestamp: t0,
      elapsedRealtimeMs: 1000,
    ),
  );
  f.sensor.emit(
    StepSensorReading(
      sensorKind: StepSensorKind.stepCounter,
      rawValue: 1000.0 + deltaSteps,
      timestamp: t0.add(const Duration(seconds: 10)),
      elapsedRealtimeMs: 11000,
    ),
  );
  await pumpUntilComplete(
    tester,
    f.tracker.waitForPendingReadings(),
    description: 'seed live steps readings 1000->${1000 + deltaSteps}',
  );
}

void main() {
  testWidgets(
    'DailyStepsPage displays automatic tracking card states and updates live without reload',
    (tester) async {
      final f = _UiTestFixture();
      try {
        await pumpUntilComplete(
          tester,
          f.tracker.syncWithAuthSession(
            status: AuthSessionStatus.authenticated,
            userId: _owner,
            generation: 1,
          ),
          description: 'tracker auth initialization',
        );

        await tester.pumpWidget(
          _wrap(
            controller: f.tracker,
            child: DailyStepsPage(
              repository: f.stepsRepo,
              trackingController: f.tracker,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('automatic_steps_card')), findsOneWidget);
        expect(find.text('Off'), findsOneWidget);
        expect(find.text('Enable automatic tracking'), findsOneWidget);

        await tester.ensureVisible(
          find.byKey(const Key('automatic_steps_toggle')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('automatic_steps_toggle')));
        await tester.pumpAndSettle();
        expect(find.text('Active (foreground)'), findsOneWidget);

        final initialReads = f.stepsRepo.getForDateCalls;
        final t0 = DateTime(f.today.year, f.today.month, f.today.day, 12, 0);
        f.sensor.emit(
          StepSensorReading(
            sensorKind: StepSensorKind.stepCounter,
            rawValue: 1000,
            timestamp: t0,
            elapsedRealtimeMs: 1000,
          ),
        );
        f.sensor.emit(
          StepSensorReading(
            sensorKind: StepSensorKind.stepCounter,
            rawValue: 1015,
            timestamp: t0.add(const Duration(seconds: 10)),
            elapsedRealtimeMs: 11000,
          ),
        );
        await pumpUntilComplete(
          tester,
          f.tracker.waitForPendingReadings(),
          description: 'DailyStepsPage readings 1000->1015',
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('daily_steps_count')), findsOneWidget);
        expect(find.text('15'), findsOneWidget);
        expect(find.text('Automatic device tracking'), findsOneWidget);
        expect(f.stepsRepo.getForDateCalls, initialReads);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        f.tracker.dispose();
      }
    },
  );

  testWidgets(
    'unsupported sensor and permanentlyDenied states preserve manual tracking',
    (tester) async {
      final f = _UiTestFixture();
      f.sensor.capabilities = const StepSensorCapabilities.unsupported();
      await pumpUntilComplete(
        tester,
        f.tracker.syncWithAuthSession(
          status: AuthSessionStatus.authenticated,
          userId: _owner,
          generation: 1,
        ),
        description: 'unsupported sensor auth initialization',
      );

      await tester.pumpWidget(
        _wrap(
          controller: f.tracker,
          child: DailyStepsPage(
            repository: f.stepsRepo,
            trackingController: f.tracker,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Sensor unavailable'), findsOneWidget);
      expect(find.byKey(const Key('record_daily_steps')), findsOneWidget);

      f.sensor.capabilities = const StepSensorCapabilities(
        isSupported: true,
        hasStepCounter: true,
        hasStepDetector: false,
        preferredSensor: StepSensorKind.stepCounter,
      );
      f.sensor.permission = StepPermissionState.permanentlyDenied;
      await pumpUntilComplete(
        tester,
        f.tracker.refreshCapabilities(),
        description: 'refresh capabilities for permanentlyDenied',
      );
      await tester.pumpAndSettle();

      expect(find.text('Permission denied'), findsOneWidget);
      expect(
        find.byKey(const Key('automatic_steps_open_settings')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'manual save notifies controller only on success and delete resets baseline',
    (tester) async {
      final f = _UiTestFixture();
      await pumpUntilComplete(
        tester,
        f.tracker.syncWithAuthSession(
          status: AuthSessionStatus.authenticated,
          userId: _owner,
          generation: 1,
        ),
        description: 'manual save auth initialization',
      );
      await pumpUntilComplete(
        tester,
        f.tracker.enable(),
        description: 'manual save tracker enable',
      );

      // Failed save must NOT mutate tracking snapshot.
      f.stepsRepo.saveRecordFailure = DailyStepsFailureKind.unavailable;
      await tester.pumpWidget(
        _wrap(
          controller: f.tracker,
          child: DailyStepsRecordFormPage(
            repository: f.stepsRepo,
            initialDate: f.today,
            trackingController: f.tracker,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('step_count_field')), '2500');
      await tester.tap(find.byKey(const Key('save_step_record')));
      await tester.pumpAndSettle();
      expect(f.tracker.snapshot.todaySteps, isNull);

      // Succeeding save re-anchors controller immediately.
      f.stepsRepo.saveRecordFailure = null;
      await tester.tap(find.byKey(const Key('save_step_record')));
      await tester.pumpAndSettle();
      expect(f.tracker.snapshot.todaySteps, 2500);
      expect(f.tracker.snapshot.isManualBaseline, isTrue);

      // Delete from details page resets today's automatic baseline.
      final savedRecord = f.stepsRepo.records.values.single;
      await tester.pumpWidget(
        _wrap(
          controller: f.tracker,
          child: StepRecordDetailsPage(
            repository: f.stepsRepo,
            record: savedRecord,
            trackingController: f.tracker,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Delete record'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();

      expect(f.tracker.snapshot.todaySteps, isNull);
      expect(f.stepsRepo.records, isEmpty);
    },
  );

  testWidgets(
    'HomePage overlays live device steps without reloading dashboard and enforces owner isolation',
    (tester) async {
      final f = _UiTestFixture();
      final homeRepo = HomeDashboardRepository(
        currentUserId: () => _owner,
        steps: f.stepsRepo,
      );
      addTearDown(homeRepo.dispose);

      await pumpUntilComplete(
        tester,
        f.tracker.syncWithAuthSession(
          status: AuthSessionStatus.authenticated,
          userId: _owner,
          generation: 1,
        ),
        description: 'HomePage auth initialization',
      );
      await pumpUntilComplete(
        tester,
        f.tracker.enable(),
        description: 'HomePage tracker enable',
      );

      await tester.pumpWidget(
        _wrap(
          controller: f.tracker,
          child: Scaffold(
            body: HomePage(
              dashboardRepository: homeRepo,
              trackingController: f.tracker,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final initialLoads = f.stepsRepo.getForDateCalls;
      final t0 = DateTime(f.today.year, f.today.month, f.today.day, 12, 0);
      f.sensor.emit(
        StepSensorReading(
          sensorKind: StepSensorKind.stepCounter,
          rawValue: 4000,
          timestamp: t0,
          elapsedRealtimeMs: 5000,
        ),
      );
      f.sensor.emit(
        StepSensorReading(
          sensorKind: StepSensorKind.stepCounter,
          rawValue: 4018,
          timestamp: t0.add(const Duration(seconds: 5)),
          elapsedRealtimeMs: 10000,
        ),
      );
      await pumpUntilComplete(
        tester,
        f.tracker.waitForPendingReadings(),
        description: 'HomePage readings 4000->4018',
      );
      await tester.pumpAndSettle();

      expect(find.text('18 steps'), findsOneWidget);
      expect(f.stepsRepo.getForDateCalls, initialLoads);

      // Switching tracker to a different owner must NOT leak Owner B steps into
      // Owner A's Home dashboard. Invoke inside runAsync() so active broadcast
      // stream cancellation completes outside FakeAsync's pump loop.
      await tester.runAsync(
        () => f.tracker.syncWithAuthSession(
          status: AuthSessionStatus.authenticated,
          userId: _otherOwner,
          generation: 2,
        ),
      );
      await tester.pumpAndSettle();
      await pumpUntilComplete(
        tester,
        f.tracker.enable(),
        description: 'HomePage enable other owner',
      );
      f.sensor.emit(
        StepSensorReading(
          sensorKind: StepSensorKind.stepCounter,
          rawValue: 9000,
          timestamp: t0.add(const Duration(seconds: 20)),
          elapsedRealtimeMs: 25000,
        ),
      );
      f.sensor.emit(
        StepSensorReading(
          sensorKind: StepSensorKind.stepCounter,
          rawValue: 9999,
          timestamp: t0.add(const Duration(seconds: 25)),
          elapsedRealtimeMs: 30000,
        ),
      );
      await pumpUntilComplete(
        tester,
        f.tracker.waitForPendingReadings(),
        description: 'HomePage other owner readings 9000->9999',
      );
      await tester.pumpAndSettle();

      expect(find.text('999 steps'), findsNothing);
    },
  );

  testWidgets(
    'HomePage does not let stale automatic snapshot overwrite newer manual record',
    (tester) async {
      final f = _UiTestFixture();
      try {
        final baseTime = DateTime.utc(
          f.today.year,
          f.today.month,
          f.today.day,
          12,
          0,
        );
        final manualRecord = DailyStepRecord(
          id: '123e4567-e89b-42d3-a456-426614174050',
          ownerUserId: _owner,
          calendarDate: f.today,
          stepCount: 3200,
          source: StepRecordingSource.manual,
          createdAt: baseTime,
          updatedAt: baseTime.add(const Duration(minutes: 10)),
        );
        f
                .stepsRepo
                .records['${f.today.year.toString().padLeft(4, '0')}-${f.today.month.toString().padLeft(2, '0')}-${f.today.day.toString().padLeft(2, '0')}'] =
            manualRecord;

        final homeRepo = HomeDashboardRepository(
          currentUserId: () => _owner,
          steps: f.stepsRepo,
        );
        addTearDown(homeRepo.dispose);

        await pumpUntilComplete(
          tester,
          f.tracker.syncWithAuthSession(
            status: AuthSessionStatus.authenticated,
            userId: _owner,
            generation: 1,
          ),
          description: 'stale manual test auth initialization',
        );
        await pumpUntilComplete(
          tester,
          f.tracker.enable(),
          description: 'stale manual test tracker enable',
        );
        f.sensor.emit(
          StepSensorReading(
            sensorKind: StepSensorKind.stepCounter,
            rawValue: 5000,
            timestamp: DateTime(
              f.today.year,
              f.today.month,
              f.today.day,
              12,
              0,
            ),
            elapsedRealtimeMs: 1000,
          ),
        );
        f.sensor.emit(
          StepSensorReading(
            sensorKind: StepSensorKind.stepCounter,
            rawValue: 5020,
            timestamp: DateTime(
              f.today.year,
              f.today.month,
              f.today.day,
              12,
              0,
              5,
            ),
            elapsedRealtimeMs: 6000,
          ),
        );
        await pumpUntilComplete(
          tester,
          f.tracker.waitForPendingReadings(),
          description: 'stale manual test readings 5000->5020',
        );
        await tester.pumpAndSettle();

        await tester.pumpWidget(
          _wrap(
            controller: f.tracker,
            child: Scaffold(
              body: HomePage(
                dashboardRepository: homeRepo,
                trackingController: f.tracker,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Newer manual record remains displayed verbatim.
        expect(find.text('3,200 steps'), findsOneWidget);
        expect(find.text('20 steps'), findsNothing);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        f.tracker.dispose();
      }
    },
  );

  testWidgets(
    'DailyStepsPage shows Sync pending and Retry sync when prior-day rollover is blocked',
    (tester) async {
      final f = _UiTestFixture();
      final yesterday = DateTime(f.today.year, f.today.month, f.today.day - 1);
      final checkpointStore = LocalStepCheckpointStore(
        store: _MemCheckpointKv(),
      );
      final prefsStore = LocalStepTrackingPreferencesStore(
        store: _MemPrefsKv(),
      );
      await pumpUntilComplete(
        tester,
        prefsStore.setEnabled(ownerUserId: _owner, enabled: true),
        description: 'prior-day rollover prefs write',
      );
      await pumpUntilComplete(
        tester,
        checkpointStore.save(
          DailyStepCheckpoint(
            ownerUserId: _owner,
            calendarDate: yesterday,
            accumulatedSteps: 17,
            sensorKind: StepSensorKind.stepCounter,
            lastCounterValue: 3017,
            lastElapsedRealtimeMs: 10000,
            lastEventTimestamp: DateTime.utc(
              yesterday.year,
              yesterday.month,
              yesterday.day,
              23,
              55,
            ),
            updatedAt: DateTime.utc(
              yesterday.year,
              yesterday.month,
              yesterday.day,
              23,
              55,
            ),
            pendingSync: true,
          ),
        ),
        description: 'prior-day rollover checkpoint seed',
      );
      f.stepsRepo.saveRecordFailure = DailyStepsFailureKind.unavailable;

      final localSync = AutomaticStepSyncCoordinator(
        repository: f.stepsRepo,
        checkpointStore: checkpointStore,
        policy: const AutomaticStepSyncPolicy(
          stepThreshold: 25,
          debounceInterval: Duration(seconds: 30),
        ),
        clock: () => DateTime(f.today.year, f.today.month, f.today.day, 12, 0),
      );
      final localTracker = AutomaticStepTrackerController(
        sensorSource: f.sensor,
        preferencesStore: prefsStore,
        syncCoordinator: localSync,
        clock: () => DateTime(f.today.year, f.today.month, f.today.day, 12, 0),
      );
      addTearDown(localTracker.dispose);

      await pumpUntilComplete(
        tester,
        localTracker.syncWithAuthSession(
          status: AuthSessionStatus.authenticated,
          userId: _owner,
          generation: 1,
        ),
        description: 'prior-day rollover auth initialization',
      );

      await tester.pumpWidget(
        _wrap(
          controller: localTracker,
          child: DailyStepsPage(
            repository: f.stepsRepo,
            trackingController: localTracker,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Sync pending'), findsOneWidget);
      expect(find.text('Retry sync'), findsOneWidget);
      expect(find.textContaining('17 unsynchronized steps'), findsOneWidget);
      expect(find.text('17'), findsNothing);

      // Retry once sync succeeds clears warning and resumes listening.
      f.stepsRepo.saveRecordFailure = null;
      final retryButton = find.byKey(const Key('automatic_steps_refresh'));
      await tester.ensureVisible(retryButton);
      await tester.pumpAndSettle();
      await tester.tap(retryButton);
      await tester.pumpAndSettle();

      expect(find.text('Active (foreground)'), findsOneWidget);
      expect(find.text('Retry sync'), findsNothing);
      expect(localTracker.snapshot.isRolloverBlocked, isFalse);
    },
  );

  group('DailyStepsPage live snapshot owner and date isolation', () {
    testWidgets(
      'unscoped DailyStepsPage displays valid live snapshot instead of Not recorded',
      (tester) async {
        final f = _UiTestFixture();
        try {
          await _seedLiveSteps(
            tester,
            f,
            ownerUserId: _owner,
            deltaSteps: 15,
          );

          await tester.pumpWidget(
            _wrap(
              controller: f.tracker,
              child: DailyStepsPage(
                repository: f.stepsRepo,
                trackingController: f.tracker,
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(f.tracker.snapshot.ownerUserId, _owner);
          expect(f.tracker.snapshot.todaySteps, 15);
          expect(find.byKey(const Key('daily_steps_count')), findsOneWidget);
          expect(find.text('15'), findsOneWidget);
          expect(find.text('Not recorded'), findsNothing);
          expect(find.text('Automatic device tracking'), findsOneWidget);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          f.tracker.dispose();
        }
      },
    );

    testWidgets(
      'session-scoped DailyStepsPage with unresolved owner fails closed and hides live snapshot',
      (tester) async {
        final f = _UiTestFixture();
        final authRepo = FakeAuthRepository(
          initialStatus: AuthSessionStatus.unauthenticated,
        );
        final session = AuthSessionController(authRepo);
        await session.start();
        addTearDown(() async {
          session.dispose();
          await authRepo.changes.close();
        });

        try {
          await _seedLiveSteps(
            tester,
            f,
            ownerUserId: _owner,
            deltaSteps: 15,
          );

          await tester.pumpWidget(
            _wrap(
              controller: f.tracker,
              sessionController: session,
              authRepository: authRepo,
              child: DailyStepsPage(
                repository: f.stepsRepo,
                trackingController: f.tracker,
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(f.tracker.snapshot.todaySteps, 15);
          expect(find.byKey(const Key('daily_steps_error')), findsOneWidget);
          expect(find.text('15'), findsNothing);
          expect(find.text('Automatic device tracking'), findsNothing);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          f.tracker.dispose();
        }
      },
    );

    testWidgets(
      'session-scoped DailyStepsPage hides snapshot from another owner and displays matching owner',
      (tester) async {
        final f = _UiTestFixture();
        final authRepo = FakeAuthRepository(
          initialStatus: AuthSessionStatus.authenticated,
          initialUserId: _owner,
        );
        final session = AuthSessionController(authRepo);
        await session.start();
        addTearDown(() async {
          session.dispose();
          await authRepo.changes.close();
        });

        try {
          await _seedLiveSteps(
            tester,
            f,
            ownerUserId: _otherOwner,
            deltaSteps: 15,
          );

          await tester.pumpWidget(
            _wrap(
              controller: f.tracker,
              sessionController: session,
              authRepository: authRepo,
              child: DailyStepsPage(
                repository: f.stepsRepo,
                trackingController: f.tracker,
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(f.tracker.snapshot.ownerUserId, _otherOwner);
          expect(f.tracker.snapshot.todaySteps, 15);
          expect(find.byKey(const Key('daily_steps_count')), findsOneWidget);
          expect(find.text('Not recorded'), findsOneWidget);
          expect(find.text('15'), findsNothing);
          expect(find.text('Automatic device tracking'), findsNothing);

          // Switching tracker to the matching owner (different UUID casing) displays live steps.
          await tester.runAsync(
            () => f.tracker.syncWithAuthSession(
              status: AuthSessionStatus.authenticated,
              userId: _owner.toUpperCase(),
              generation: 2,
            ),
          );
          await tester.pumpAndSettle();
          await pumpUntilComplete(
            tester,
            f.tracker.enable(),
            description: 'enable tracker for matching owner',
          );
          final t0 = DateTime(f.today.year, f.today.month, f.today.day, 12, 1);
          f.sensor.emit(
            StepSensorReading(
              sensorKind: StepSensorKind.stepCounter,
              rawValue: 2000,
              timestamp: t0,
              elapsedRealtimeMs: 20000,
            ),
          );
          f.sensor.emit(
            StepSensorReading(
              sensorKind: StepSensorKind.stepCounter,
              rawValue: 2015,
              timestamp: t0.add(const Duration(seconds: 5)),
              elapsedRealtimeMs: 25000,
            ),
          );
          await pumpUntilComplete(
            tester,
            f.tracker.waitForPendingReadings(),
            description: 'matching owner readings 2000->2015',
          );
          await tester.pumpAndSettle();

          expect(find.text('15'), findsOneWidget);
          expect(find.text('Not recorded'), findsNothing);
          expect(find.text('Automatic device tracking'), findsOneWidget);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          f.tracker.dispose();
        }
      },
    );

    testWidgets(
      'DailyStepsPage rejects live snapshots with mismatched date or disabled state',
      (tester) async {
        final today = _todayLocal();
        final yesterday = DateTime(today.year, today.month, today.day - 1);
        final yesterdayNoon = DateTime(
          yesterday.year,
          yesterday.month,
          yesterday.day,
          12,
          0,
        );
        final staleFixture = _UiTestFixture(clockNow: yesterdayNoon);
        try {
          await _seedLiveSteps(
            tester,
            staleFixture,
            ownerUserId: _owner,
            deltaSteps: 15,
            timestamp: yesterdayNoon,
          );

          await tester.pumpWidget(
            _wrap(
              controller: staleFixture.tracker,
              child: DailyStepsPage(
                repository: staleFixture.stepsRepo,
                trackingController: staleFixture.tracker,
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(staleFixture.tracker.snapshot.ownerUserId, _owner);
          expect(staleFixture.tracker.snapshot.todaySteps, 15);
          expect(
            staleFixture.tracker.snapshot.activeDate,
            stepsCalendarDate(yesterday),
          );
          expect(find.byKey(const Key('daily_steps_count')), findsOneWidget);
          expect(find.text('Not recorded'), findsOneWidget);
          expect(find.text('15'), findsNothing);
          expect(find.text('Automatic device tracking'), findsNothing);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          staleFixture.tracker.dispose();
        }

        // Disabled tracking snapshot is not rendered as active live steps.
        final todayFixture = _UiTestFixture();
        try {
          await _seedLiveSteps(
            tester,
            todayFixture,
            ownerUserId: _owner,
            deltaSteps: 15,
          );

          await tester.pumpWidget(
            _wrap(
              controller: todayFixture.tracker,
              child: DailyStepsPage(
                repository: todayFixture.stepsRepo,
                trackingController: todayFixture.tracker,
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('15'), findsOneWidget);

          await tester.runAsync(() => todayFixture.tracker.disable());
          await tester.pumpAndSettle();

          expect(todayFixture.tracker.snapshot.isEnabled, isFalse);
          expect(find.text('Not recorded'), findsOneWidget);
          expect(find.text('15'), findsNothing);
          expect(find.text('Automatic device tracking'), findsNothing);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          todayFixture.tracker.dispose();
        }
      },
    );
  });
}
