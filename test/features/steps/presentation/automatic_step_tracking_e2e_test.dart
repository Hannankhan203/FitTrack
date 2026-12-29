import 'dart:async';

import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/home/domain/home_dashboard_repository.dart';
import 'package:fittrack/features/home/presentation/home_page.dart';
import 'package:fittrack/features/steps/data/automatic_step_sync_coordinator.dart';
import 'package:fittrack/features/steps/data/local_step_checkpoint_store.dart';
import 'package:fittrack/features/steps/data/local_step_tracking_preferences_store.dart';
import 'package:fittrack/features/steps/domain/daily_step_checkpoint.dart';
import 'package:fittrack/features/steps/domain/daily_step_record.dart';
import 'package:fittrack/features/steps/domain/daily_steps_repository.dart';
import 'package:fittrack/features/steps/domain/daily_steps_values.dart';
import 'package:fittrack/features/steps/domain/step_checkpoint_store.dart';
import 'package:fittrack/features/steps/domain/step_goal.dart';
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
import '../support/pump_until_complete.dart';

const _ownerA = '123e4567-e89b-42d3-a456-426614174011';
const _ownerB = '123e4567-e89b-42d3-a456-426614174022';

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

class _ManualTimer implements Timer {
  _ManualTimer(this.duration, this._callback);

  final Duration duration;
  final void Function() _callback;
  bool _active = true;

  @override
  bool get isActive => _active;

  @override
  int get tick => _active ? 0 : 1;

  @override
  void cancel() => _active = false;

  void fire() {
    if (!_active) return;
    _active = false;
    _callback();
  }
}

class _FakeSensor implements StepSensorSource {
  final StreamController<StepSensorReading> _stream =
      StreamController<StepSensorReading>.broadcast();

  StepSensorCapabilities capabilities = const StepSensorCapabilities(
    isSupported: true,
    hasStepCounter: true,
    hasStepDetector: true,
    preferredSensor: StepSensorKind.stepCounter,
  );
  StepPermissionState permission = StepPermissionState.granted;
  int startCalls = 0;
  int stopCalls = 0;

  @override
  Future<StepSensorCapabilities> getCapabilities() async => capabilities;

  @override
  Future<StepPermissionState> checkPermission() async => permission;

  @override
  Future<StepPermissionState> requestPermission() async => permission;

  @override
  Future<bool> openAppSettings() async => true;

  @override
  Future<StepSensorStartResult> startListening() async {
    startCalls++;
    if (!capabilities.isSupported) {
      return const StepSensorStartResult.unsupported();
    }
    if (!permission.isAllowed) {
      return StepSensorStartResult(
        started: false,
        status: permission == StepPermissionState.permanentlyDenied
            ? StepTrackingStatus.permissionPermanentlyDenied
            : StepTrackingStatus.permissionRequired,
        activeSensor: StepSensorKind.none,
        permissionState: permission,
      );
    }
    return StepSensorStartResult(
      started: true,
      status: StepTrackingStatus.listening,
      activeSensor: capabilities.preferredSensor,
      permissionState: permission,
    );
  }

  @override
  Future<void> stopListening() async {
    stopCalls++;
  }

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

class _OwnerScopedFakeStepsRepo implements DailyStepsRepository {
  String? activeOwner = _ownerA;
  final Map<String, DailyStepRecord> records = <String, DailyStepRecord>{};
  final List<DailyStepRecordDraft> savedDrafts = <DailyStepRecordDraft>[];
  int getForDateCalls = 0;
  int saveForDateCalls = 0;
  int maxConcurrentSaves = 0;
  int _activeSaves = 0;
  int _seq = 1;
  DateTime serverClock = DateTime.utc(2026, 12, 28, 12, 0);
  Completer<void>? saveGate;
  Completer<void>? onSaveEntered;

  String _key(String owner, DateTime date) =>
      '${owner.toLowerCase()}::${formatStepsDate(date)}';

  @override
  Future<DailyStepsResult<DailyStepRecord?>> getForDate(
    DateTime calendarDate,
  ) async {
    getForDateCalls++;
    final owner = activeOwner;
    if (owner == null) {
      return const DailyStepsFailure(DailyStepsFailureKind.unauthenticated);
    }
    return DailyStepsSuccess(records[_key(owner, calendarDate)]);
  }

  @override
  Future<DailyStepsResult<DailyStepRecord>> saveForDate(
    DailyStepRecordDraft draft, {
    String? updateRecordId,
    DateTime? expectedUpdatedAt,
  }) async {
    saveForDateCalls++;
    savedDrafts.add(draft);
    _activeSaves++;
    if (_activeSaves > maxConcurrentSaves) {
      maxConcurrentSaves = _activeSaves;
    }
    if (onSaveEntered != null && !onSaveEntered!.isCompleted) {
      onSaveEntered!.complete();
    }
    try {
      await saveGate?.future;
      final owner = activeOwner;
      if (owner == null) {
        return const DailyStepsFailure(DailyStepsFailureKind.unauthenticated);
      }
      final key = _key(owner, draft.calendarDate);
      final existing = records[key];
      if (existing == null && updateRecordId != null) {
        return const DailyStepsFailure(DailyStepsFailureKind.notFound);
      }
      if (existing != null && existing.id != updateRecordId) {
        return const DailyStepsFailure(DailyStepsFailureKind.conflict);
      }
      if (existing != null &&
          expectedUpdatedAt != null &&
          !existing.updatedAt.isAtSameMomentAs(expectedUpdatedAt.toUtc())) {
        return const DailyStepsFailure(DailyStepsFailureKind.conflict);
      }
      serverClock = serverClock.add(const Duration(seconds: 1));
      final saved = DailyStepRecord(
        id: existing?.id ?? '123e4567-e89b-42d3-a456-426614174${300 + _seq++}',
        ownerUserId: owner,
        calendarDate: draft.calendarDate,
        stepCount: draft.stepCount,
        source: draft.source,
        createdAt: existing?.createdAt ?? serverClock,
        updatedAt: serverClock,
      );
      records[key] = saved;
      return DailyStepsSuccess(saved);
    } finally {
      _activeSaves--;
    }
  }

  @override
  Future<DailyStepsResult<void>> delete(
    String id, {
    DateTime? expectedUpdatedAt,
  }) async {
    final owner = activeOwner;
    if (owner == null) {
      return const DailyStepsFailure(DailyStepsFailureKind.unauthenticated);
    }
    final entry = records.entries
        .where((e) => e.value.id == id && e.value.ownerUserId == owner)
        .firstOrNull;
    if (entry == null) {
      return const DailyStepsFailure(DailyStepsFailureKind.notFound);
    }
    records.remove(entry.key);
    return const DailyStepsSuccess(null);
  }

  @override
  Future<DailyStepsResult<List<DailyStepRecord>>> list({
    required DateTime from,
    required DateTime through,
    DateTime? beforeDate,
    int limit = 30,
  }) async {
    final owner = activeOwner;
    if (owner == null) {
      return const DailyStepsFailure(DailyStepsFailureKind.unauthenticated);
    }
    final matching = records.values
        .where(
          (r) =>
              r.ownerUserId == owner &&
              !r.calendarDate.isBefore(from) &&
              !r.calendarDate.isAfter(through) &&
              (beforeDate == null || r.calendarDate.isBefore(beforeDate)),
        )
        .toList()
      ..sort((a, b) => b.calendarDate.compareTo(a.calendarDate));
    return DailyStepsSuccess(matching.take(limit).toList(growable: false));
  }

  @override
  Future<DailyStepsResult<DailyStepRecord>> create(
    DailyStepRecordDraft draft,
  ) => saveForDate(draft);

  @override
  Future<DailyStepsResult<DailyStepRecord>> update(
    String id,
    DailyStepRecordDraft draft, {
    DateTime? expectedUpdatedAt,
  }) => saveForDate(
    draft,
    updateRecordId: id,
    expectedUpdatedAt: expectedUpdatedAt,
  );

  @override
  Future<DailyStepsResult<StepGoal?>> getGoal() async =>
      const DailyStepsSuccess(null);

  @override
  Future<DailyStepsResult<StepGoal>> saveGoal(StepGoalDraft draft) =>
      throw UnimplementedError();
}

Widget _appScope({
  required AutomaticStepTrackerController controller,
  required Widget child,
}) => FitTrackMotionScope(
  config: const FitTrackMotionConfig(reducedMotion: true),
  child: AutomaticStepTrackerScope(
    controller: controller,
    child: MaterialApp(theme: AppTheme.light, home: child),
  ),
);

Future<void> _drain([int ticks = 8]) async {
  for (var i = 0; i < ticks; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

final class _E2eTestFixture {
  _E2eTestFixture() {
    final now = DateTime.now();
    today = DateTime(now.year, now.month, now.day);
    fakeNow = DateTime(today.year, today.month, today.day, 12, 0);
    checkpointKv = _MemCheckpointKv();
    prefsKv = _MemPrefsKv();
    checkpointStore = LocalStepCheckpointStore(store: checkpointKv);
    prefsStore = LocalStepTrackingPreferencesStore(store: prefsKv);
    sensor = _FakeSensor();
    stepsRepo = _OwnerScopedFakeStepsRepo();
    timers = <_ManualTimer>[];
    syncCoordinator = AutomaticStepSyncCoordinator(
      repository: stepsRepo,
      checkpointStore: checkpointStore,
      policy: const AutomaticStepSyncPolicy(
        stepThreshold: 25,
        debounceInterval: Duration(seconds: 30),
      ),
      clock: () => fakeNow,
      timerFactory: (duration, callback) {
        final timer = _ManualTimer(duration, callback);
        timers.add(timer);
        return timer;
      },
    );
    tracker = AutomaticStepTrackerController(
      sensorSource: sensor,
      preferencesStore: prefsStore,
      syncCoordinator: syncCoordinator,
      clock: () => fakeNow,
    );
    addTearDown(sensor.close);
    addTearDown(tracker.dispose);
  }

  late final DateTime today;
  late DateTime fakeNow;
  late final _MemCheckpointKv checkpointKv;
  late final _MemPrefsKv prefsKv;
  late final LocalStepCheckpointStore checkpointStore;
  late final LocalStepTrackingPreferencesStore prefsStore;
  late final _FakeSensor sensor;
  late final _OwnerScopedFakeStepsRepo stepsRepo;
  late final List<_ManualTimer> timers;
  late final AutomaticStepSyncCoordinator syncCoordinator;
  late final AutomaticStepTrackerController tracker;
}

void main() {
  testWidgets(
    'end-to-end foreground flow syncs sensor -> checkpoint -> device record -> Daily Steps & Home consistently',
    (tester) async {
      final f = _E2eTestFixture();
      final homeRepo = HomeDashboardRepository(
        currentUserId: () => _ownerA,
        steps: f.stepsRepo,
      );
      addTearDown(homeRepo.dispose);

      await pumpUntilComplete(
        tester,
        f.tracker.syncWithAuthSession(
          status: AuthSessionStatus.authenticated,
          userId: _ownerA,
          generation: 1,
        ),
        description: 'E2E foreground auth initialization',
      );
      await pumpUntilComplete(
        tester,
        f.tracker.enable(),
        description: 'E2E foreground tracker enable',
      );

      await tester.pumpWidget(
        _appScope(
          controller: f.tracker,
          child: Scaffold(
            body: HomePage(
              dashboardRepository: homeRepo,
              trackingController: f.tracker,
              clock: () => f.fakeNow,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final homeInitialLoads = f.stepsRepo.getForDateCalls;

      // 1. Initial anchor never writes a 0-step remote row.
      f.sensor.emit(
        StepSensorReading(
          sensorKind: StepSensorKind.stepCounter,
          rawValue: 1000,
          timestamp: f.fakeNow,
          elapsedRealtimeMs: 1000,
        ),
      );
      await pumpUntilComplete(
        tester,
        f.tracker.waitForPendingReadings(),
        description: 'E2E initial anchor reading 1000',
      );
      await tester.pumpAndSettle();
      expect(f.stepsRepo.saveForDateCalls, 0);
      expect(f.tracker.snapshot.todaySteps, isNull);

      // 2. Sub-threshold reading (+12) persists locally, defers remote sync, and updates Home immediately.
      f.sensor.emit(
        StepSensorReading(
          sensorKind: StepSensorKind.stepCounter,
          rawValue: 1012,
          timestamp: f.fakeNow.add(const Duration(seconds: 5)),
          elapsedRealtimeMs: 6000,
        ),
      );
      await pumpUntilComplete(
        tester,
        f.tracker.waitForPendingReadings(),
        description: 'E2E sub-threshold reading 1012',
      );
      await tester.pumpAndSettle();
      expect(f.stepsRepo.saveForDateCalls, 0);
      expect(f.stepsRepo.getForDateCalls, homeInitialLoads);
      expect(find.text('12 steps'), findsOneWidget);
      final localCheckpoint =
          (await pumpUntilComplete(
                tester,
                f.checkpointStore.load(ownerUserId: _ownerA),
                description: 'E2E checkpoint load',
              )
              as StepCheckpointStoreSuccess<DailyStepCheckpoint?>)
              .value;
      expect(localCheckpoint?.accumulatedSteps, 12);
      expect(localCheckpoint?.pendingSync, isTrue);

      // 3. Debounce timer fires -> syncs StepRecordingSource.device to repository.
      f.fakeNow = f.fakeNow.add(const Duration(seconds: 30));
      f.timers.single.fire();
      await pumpUntilComplete(
        tester,
        f.syncCoordinator.flush(ownerUserId: _ownerA),
        description: 'E2E debounced sync flush',
      );
      await tester.pumpAndSettle();
      expect(f.stepsRepo.saveForDateCalls, 1);
      final remote = f.stepsRepo.records.values.single;
      expect(remote.source, StepRecordingSource.device);
      expect(remote.stepCount, 12);

      // 4. Daily Steps displays the exact same count & source label.
      await tester.pumpWidget(
        _appScope(
          controller: f.tracker,
          child: DailyStepsPage(
            repository: f.stepsRepo,
            trackingController: f.tracker,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('12'), findsOneWidget);
      expect(find.text('Automatic device tracking'), findsOneWidget);
    },
  );

  testWidgets(
    'end-to-end manual edit re-anchors baseline and manual delete lets fresh post-delete steps appear immediately',
    (tester) async {
      final f = _E2eTestFixture();
      final homeRepo = HomeDashboardRepository(
        currentUserId: () => _ownerA,
        steps: f.stepsRepo,
      );
      addTearDown(homeRepo.dispose);

      await pumpUntilComplete(
        tester,
        f.tracker.syncWithAuthSession(
          status: AuthSessionStatus.authenticated,
          userId: _ownerA,
          generation: 1,
        ),
        description: 'E2E manual edit auth initialization',
      );
      await pumpUntilComplete(
        tester,
        f.tracker.enable(),
        description: 'E2E manual edit tracker enable',
      );

      // Sync initial 30 device steps.
      f.sensor.emit(
        StepSensorReading(
          sensorKind: StepSensorKind.stepCounter,
          rawValue: 2000,
          timestamp: f.fakeNow,
          elapsedRealtimeMs: 1000,
        ),
      );
      f.sensor.emit(
        StepSensorReading(
          sensorKind: StepSensorKind.stepCounter,
          rawValue: 2030,
          timestamp: f.fakeNow.add(const Duration(seconds: 10)),
          elapsedRealtimeMs: 11000,
        ),
      );
      await pumpUntilComplete(
        tester,
        f.tracker.waitForPendingReadings(),
        description: 'E2E initial device sync 2000->2030',
      );
      await tester.pumpAndSettle();
      expect(f.stepsRepo.records.values.single.stepCount, 30);

      // Manual edit via form page sets authoritative baseline to 1,500.
      await tester.pumpWidget(
        _appScope(
          controller: f.tracker,
          child: DailyStepsRecordFormPage(
            repository: f.stepsRepo,
            initialDate: f.today,
            trackingController: f.tracker,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('step_count_field')), '1500');
      await tester.tap(find.byKey(const Key('save_step_record')));
      await tester.pumpAndSettle();
      expect(f.tracker.snapshot.todaySteps, 1500);
      expect(f.tracker.snapshot.isManualBaseline, isTrue);

      // Next counter event anchors (+0), then +20 adds only new steps -> 1,520.
      f.sensor.emit(
        StepSensorReading(
          sensorKind: StepSensorKind.stepCounter,
          rawValue: 2040,
          timestamp: f.fakeNow.add(const Duration(seconds: 20)),
          elapsedRealtimeMs: 21000,
        ),
      );
      f.sensor.emit(
        StepSensorReading(
          sensorKind: StepSensorKind.stepCounter,
          rawValue: 2060,
          timestamp: f.fakeNow.add(const Duration(seconds: 30)),
          elapsedRealtimeMs: 31000,
        ),
      );
      await pumpUntilComplete(
        tester,
        f.tracker.waitForPendingReadings(),
        description: 'E2E post-manual readings 2040->2060',
      );
      await tester.pumpAndSettle();
      expect(f.tracker.snapshot.todaySteps, 1520);

      // Delete today's record via StepRecordDetailsPage pushed above a valid
      // host route so Navigator.pop(true) returns to a non-empty route stack.
      final currentRecord = f.stepsRepo.records.values.single;
      bool? deletePopResult;
      await tester.pumpWidget(
        _appScope(
          controller: f.tracker,
          child: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: FilledButton(
                  key: const Key('open_step_details_host'),
                  onPressed: () async {
                    deletePopResult = await Navigator.of(context).push<bool>(
                      MaterialPageRoute<bool>(
                        builder: (_) => StepRecordDetailsPage(
                          repository: f.stepsRepo,
                          record: currentRecord,
                          trackingController: f.tracker,
                        ),
                      ),
                    );
                  },
                  child: const Text('Open details'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('open_step_details_host')));
      await tester.pumpAndSettle();
      expect(find.byType(StepRecordDetailsPage), findsOneWidget);
      await tester.tap(find.text('Delete record'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(deletePopResult, isTrue);
      expect(find.byType(StepRecordDetailsPage), findsNothing);
      expect(find.byKey(const Key('open_step_details_host')), findsOneWidget);
      expect(f.tracker.snapshot.todaySteps, isNull);
      expect(f.stepsRepo.records, isEmpty);

      // Fresh post-delete steps (+11) must appear immediately on Home without resurrecting 1,520.
      await tester.pumpWidget(
        _appScope(
          controller: f.tracker,
          child: Scaffold(
            body: HomePage(
              dashboardRepository: homeRepo,
              trackingController: f.tracker,
              clock: () => f.fakeNow,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      f.sensor.emit(
        StepSensorReading(
          sensorKind: StepSensorKind.stepCounter,
          rawValue: 2100,
          timestamp: f.fakeNow.add(const Duration(minutes: 2)),
          elapsedRealtimeMs: 121000,
        ),
      );
      f.sensor.emit(
        StepSensorReading(
          sensorKind: StepSensorKind.stepCounter,
          rawValue: 2111,
          timestamp: f.fakeNow.add(const Duration(minutes: 2, seconds: 5)),
          elapsedRealtimeMs: 126000,
        ),
      );
      await pumpUntilComplete(
        tester,
        f.tracker.waitForPendingReadings(),
        description: 'E2E post-delete readings 2100->2111',
      );
      await tester.pumpAndSettle();
      expect(find.text('11 steps'), findsOneWidget);
      expect(find.text('1,520 steps'), findsNothing);
    },
  );

  test(
    'auth switch isolates Owner A and Owner B state, blocks stale writes, and restores Owner A on switch-back',
    () async {
      final f = _E2eTestFixture();
      final authRepo = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
        initialUserId: _ownerA,
      );
      final auth = AuthSessionController(authRepo);
      addTearDown(auth.dispose);
      addTearDown(() => authRepo.changes.close());

      f.tracker.bindAuthController(auth);
      await auth.start();
      await _drain();
      await f.tracker.enable();

      // Owner A accumulates 16 sub-threshold steps (pending local only).
      f.sensor.emit(
        StepSensorReading(
          sensorKind: StepSensorKind.stepCounter,
          rawValue: 500,
          timestamp: f.fakeNow,
          elapsedRealtimeMs: 1000,
        ),
      );
      f.sensor.emit(
        StepSensorReading(
          sensorKind: StepSensorKind.stepCounter,
          rawValue: 516,
          timestamp: f.fakeNow.add(const Duration(seconds: 5)),
          elapsedRealtimeMs: 6000,
        ),
      );
      await _drain();
      expect(f.tracker.snapshot.todaySteps, 16);
      expect(f.stepsRepo.saveForDateCalls, 0);

      // Sign out Owner A -> stops listening, clears visible state, no post-signout write.
      f.stepsRepo.activeOwner = null;
      authRepo.emitSession(AuthSessionStatus.unauthenticated);
      await _drain();
      expect(f.tracker.snapshot.ownerUserId, isNull);
      expect(f.tracker.snapshot.todaySteps, isNull);
      expect(f.tracker.snapshot.isListening, isFalse);
      expect(f.stepsRepo.saveForDateCalls, 0);

      // Sign in Owner B -> must NOT inherit Owner A opt-in or checkpoint.
      f.stepsRepo.activeOwner = _ownerB;
      authRepo.emitSession(AuthSessionStatus.authenticated, userId: _ownerB);
      await _drain();
      expect(f.tracker.snapshot.ownerUserId, _ownerB);
      expect(f.tracker.snapshot.isEnabled, isFalse);
      expect(f.tracker.snapshot.todaySteps, isNull);
      expect(f.tracker.snapshot.isListening, isFalse);

      // Switch back to Owner A -> restores only Owner A's preference and checkpoint.
      f.stepsRepo.activeOwner = _ownerA;
      authRepo.emitSession(AuthSessionStatus.authenticated, userId: _ownerA);
      await _drain();
      expect(f.tracker.snapshot.ownerUserId, _ownerA);
      expect(f.tracker.snapshot.isEnabled, isTrue);
      expect(f.tracker.snapshot.todaySteps, 16);
      expect(f.tracker.snapshot.isListening, isTrue);
    },
  );

  test(
    'lifecycle pause during in-flight sync serializes writes, resume refreshes permission, and midnight rollover avoids spurious zero write',
    () async {
      final f = _E2eTestFixture();
      await f.tracker.syncWithAuthSession(
        status: AuthSessionStatus.authenticated,
        userId: _ownerA,
        generation: 1,
      );
      await f.tracker.enable();
      expect(f.sensor.startCalls, 1);

      final gate = Completer<void>();
      final entered = Completer<void>();
      f.stepsRepo.saveGate = gate;
      f.stepsRepo.onSaveEntered = entered;

      // Trigger immediate threshold sync (30 steps).
      f.sensor.emit(
        StepSensorReading(
          sensorKind: StepSensorKind.stepCounter,
          rawValue: 1000,
          timestamp: f.fakeNow,
          elapsedRealtimeMs: 1000,
        ),
      );
      f.sensor.emit(
        StepSensorReading(
          sensorKind: StepSensorKind.stepCounter,
          rawValue: 1030,
          timestamp: f.fakeNow.add(const Duration(seconds: 5)),
          elapsedRealtimeMs: 6000,
        ),
      );
      await entered.future;

      // Pause while sync is still in flight; flush must await without concurrent writes.
      final pauseFuture = f.tracker.setForeground(false);
      await _drain();
      expect(f.stepsRepo.maxConcurrentSaves, 1);
      f.stepsRepo.saveGate = null;
      gate.complete();
      await pauseFuture;
      expect(f.tracker.snapshot.isListening, isFalse);

      // Resume with permission revoked then restored in Settings.
      f.sensor.permission = StepPermissionState.permanentlyDenied;
      await f.tracker.setForeground(true);
      expect(f.tracker.snapshot.isListening, isFalse);
      expect(f.tracker.snapshot.canOpenAppSettings, isTrue);

      await f.tracker.setForeground(false);
      f.sensor.permission = StepPermissionState.granted;
      await f.tracker.setForeground(true);
      expect(f.tracker.snapshot.isListening, isTrue);
      expect(f.sensor.startCalls, 2);

      // Advance clock across midnight and emit a new counter reading -> flushes yesterday (already synced)
      // and starts today at 0 with NO spurious 0-step remote write.
      final nextDay = f.fakeNow.add(const Duration(days: 1));
      f.fakeNow = nextDay;
      final savesBeforeRollover = f.stepsRepo.saveForDateCalls;
      f.sensor.emit(
        StepSensorReading(
          sensorKind: StepSensorKind.stepCounter,
          rawValue: 1500,
          timestamp: nextDay,
          elapsedRealtimeMs: 86406000,
        ),
      );
      await _drain();
      expect(f.tracker.snapshot.activeDate, stepsCalendarDate(nextDay));
      expect(f.tracker.snapshot.todaySteps, isNull);
      expect(f.stepsRepo.saveForDateCalls, savesBeforeRollover);
    },
  );
}
