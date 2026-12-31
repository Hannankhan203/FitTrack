import 'dart:async';

import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/steps/data/automatic_step_sync_coordinator.dart';
import 'package:fittrack/features/steps/data/local_step_checkpoint_store.dart';
import 'package:fittrack/features/steps/data/local_step_sync_queue_store.dart';
import 'package:fittrack/features/steps/data/local_step_tracking_preferences_store.dart';
import 'package:fittrack/features/steps/domain/daily_step_checkpoint.dart';
import 'package:fittrack/features/steps/domain/daily_step_record.dart';
import 'package:fittrack/features/steps/domain/daily_steps_repository.dart';
import 'package:fittrack/features/steps/domain/daily_steps_values.dart';
import 'package:fittrack/features/steps/domain/pending_step_sync_batch.dart';
import 'package:fittrack/features/steps/domain/step_checkpoint_store.dart';
import 'package:fittrack/features/steps/domain/step_goal.dart';
import 'package:fittrack/features/steps/domain/step_sensor_source.dart';
import 'package:fittrack/features/steps/domain/step_sync_queue_store.dart';
import 'package:fittrack/features/steps/domain/step_tracking_models.dart';
import 'package:fittrack/features/steps/presentation/automatic_step_tracker_controller.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../fakes/fake_auth_repository.dart';

const _ownerA = '123e4567-e89b-42d3-a456-426614174011';
const _ownerB = '123e4567-e89b-42d3-a456-426614174022';

class _InMemoryCheckpointKv implements StepCheckpointKeyValueStore {
  final Map<String, String> values = <String, String>{};
  bool failWrite = false;

  @override
  Future<String?> readString(String key) async => values[key];

  @override
  Future<bool> writeString(String key, String value) async {
    if (failWrite) return false;
    values[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    values.remove(key);
    return true;
  }
}

class _InMemoryQueueKv implements StepSyncQueueKeyValueStore {
  final Map<String, String> values = <String, String>{};
  bool failWrite = false;

  @override
  Future<String?> readString(String key) async => values[key];

  @override
  Future<bool> writeString(String key, String value) async {
    if (failWrite) return false;
    values[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    values.remove(key);
    return true;
  }
}

class _InMemoryPrefsKv implements StepTrackingPreferenceKeyValueStore {
  final Map<String, Object> values = <String, Object>{};
  bool failWrite = false;
  Completer<void>? readGate;

  @override
  Future<Object?> read(String key) async {
    await readGate?.future;
    return values[key];
  }

  @override
  Future<bool> writeBool(String key, bool value) async {
    if (failWrite) return false;
    values[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    values.remove(key);
    return true;
  }
}

class _FakeStepSensorSource implements StepSensorSource {
  final StreamController<StepSensorReading> _controller =
      StreamController<StepSensorReading>.broadcast();

  StepSensorCapabilities capabilities = const StepSensorCapabilities(
    isSupported: true,
    hasStepCounter: true,
    hasStepDetector: true,
    preferredSensor: StepSensorKind.stepCounter,
  );
  StepPermissionState permission = StepPermissionState.granted;
  StepPermissionState permissionAfterRequest = StepPermissionState.granted;
  StepSensorStartResult? startOverride;
  bool throwOnStart = false;
  bool openSettingsResult = true;

  int getCapabilitiesCalls = 0;
  int checkPermissionCalls = 0;
  int requestPermissionCalls = 0;
  int openAppSettingsCalls = 0;
  int startListeningCalls = 0;
  int stopListeningCalls = 0;
  Completer<void>? capabilitiesGate;
  Future<void> Function()? onStartListening;
  Future<void> Function()? onStopListening;

  @override
  Future<StepSensorCapabilities> getCapabilities() async {
    getCapabilitiesCalls++;
    await capabilitiesGate?.future;
    return capabilities;
  }

  @override
  Future<StepPermissionState> checkPermission() async {
    checkPermissionCalls++;
    return permission;
  }

  @override
  Future<StepPermissionState> requestPermission() async {
    requestPermissionCalls++;
    permission = permissionAfterRequest;
    return permissionAfterRequest;
  }

  @override
  Future<bool> openAppSettings() async {
    openAppSettingsCalls++;
    return openSettingsResult;
  }

  @override
  Future<StepSensorStartResult> startListening() async {
    startListeningCalls++;
    await onStartListening?.call();
    if (throwOnStart) throw StateError('sensor start failure');
    if (startOverride != null) return startOverride!;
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
    stopListeningCalls++;
    await onStopListening?.call();
  }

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

  final List<
    ({
      String ownerUserId,
      bool trackingEnabled,
      bool hasPendingPriorDayBlock,
      String? lastKnownStepDate,
    })
  >
  bootRestoreSyncCalls = [];

  @override
  Future<BootRestoreSyncResult> syncBootRestoreState({
    required String ownerUserId,
    required bool trackingEnabled,
    required bool hasPendingPriorDayBlock,
    String? lastKnownStepDate,
  }) async {
    bootRestoreSyncCalls.add((
      ownerUserId: ownerUserId,
      trackingEnabled: trackingEnabled,
      hasPendingPriorDayBlock: hasPendingPriorDayBlock,
      lastKnownStepDate: lastKnownStepDate,
    ));
    return const BootRestoreSyncResult.unsupported();
  }

  @override
  Future<BootRestoreSyncResult> clearBootRestoreState({
    required String ownerUserId,
  }) async => const BootRestoreSyncResult.unsupported();

  @override
  Stream<StepSensorReading> get readings => _controller.stream;

  void emitReading(StepSensorReading reading) => _controller.add(reading);

  void emitError(Object error) => _controller.addError(error);

  Future<void> close() => _controller.close();
}

class _FakeStepsRepo implements DailyStepsRepository {
  String activeOwner = _ownerA;
  final Map<String, DailyStepRecord> records = <String, DailyStepRecord>{};
  final List<DailyStepRecordDraft> savedDrafts = <DailyStepRecordDraft>[];
  int saveForDateCalls = 0;
  int _seq = 1;
  DateTime serverClock = DateTime.utc(2026, 12, 28, 12, 0);
  DailyStepsFailureKind? saveFailure;

  String _key(String owner, DateTime date) =>
      '${owner.toLowerCase()}::${formatStepsDate(date)}';

  DailyStepRecord seed({
    required String owner,
    required DateTime date,
    required int steps,
    required StepRecordingSource source,
    String? id,
    DateTime? updatedAt,
  }) {
    final ts = (updatedAt ?? serverClock).toUtc();
    final record = DailyStepRecord(
      id: id ?? '123e4567-e89b-42d3-a456-426614174${200 + _seq++}',
      ownerUserId: owner,
      calendarDate: date,
      stepCount: steps,
      source: source,
      createdAt: ts,
      updatedAt: ts,
    );
    records[_key(owner, date)] = record;
    return record;
  }

  @override
  Future<DailyStepsResult<DailyStepRecord?>> getForDate(
    DateTime calendarDate,
  ) async => DailyStepsSuccess(records[_key(activeOwner, calendarDate)]);

  @override
  Future<DailyStepsResult<DailyStepRecord>> saveForDate(
    DailyStepRecordDraft draft, {
    String? updateRecordId,
    DateTime? expectedUpdatedAt,
  }) async {
    saveForDateCalls++;
    savedDrafts.add(draft);
    if (saveFailure != null) {
      return DailyStepsFailure(saveFailure!);
    }
    final key = _key(activeOwner, draft.calendarDate);
    final existing = records[key];
    if (existing == null && updateRecordId != null) {
      return const DailyStepsFailure(DailyStepsFailureKind.notFound);
    }
    if (existing != null && updateRecordId != existing.id) {
      return const DailyStepsFailure(DailyStepsFailureKind.conflict);
    }
    if (existing != null &&
        expectedUpdatedAt != null &&
        !existing.updatedAt.isAtSameMomentAs(expectedUpdatedAt.toUtc())) {
      return const DailyStepsFailure(DailyStepsFailureKind.conflict);
    }
    serverClock = serverClock.add(const Duration(seconds: 1));
    final saved = DailyStepRecord(
      id: existing?.id ?? '123e4567-e89b-42d3-a456-426614174${200 + _seq++}',
      ownerUserId: activeOwner,
      calendarDate: draft.calendarDate,
      stepCount: draft.stepCount,
      source: draft.source,
      createdAt: existing?.createdAt ?? serverClock,
      updatedAt: serverClock,
    );
    records[key] = saved;
    return DailyStepsSuccess(saved);
  }

  @override
  Future<DailyStepsResult<DailyStepRecord>> create(
    DailyStepRecordDraft draft,
  ) => throw UnimplementedError();

  @override
  Future<DailyStepsResult<DailyStepRecord>> update(
    String id,
    DailyStepRecordDraft draft, {
    DateTime? expectedUpdatedAt,
  }) => throw UnimplementedError();

  @override
  Future<DailyStepsResult<void>> delete(
    String id, {
    DateTime? expectedUpdatedAt,
  }) => throw UnimplementedError();

  @override
  Future<DailyStepsResult<List<DailyStepRecord>>> list({
    required DateTime from,
    required DateTime through,
    DateTime? beforeDate,
    int limit = 30,
  }) => throw UnimplementedError();

  @override
  Future<DailyStepsResult<StepGoal?>> getGoal() => throw UnimplementedError();

  @override
  Future<DailyStepsResult<StepGoal>> saveGoal(StepGoalDraft draft) =>
      throw UnimplementedError();
}

Future<void> _flushMicrotasks([int turns = 8]) async {
  for (var i = 0; i < turns; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  late _InMemoryCheckpointKv checkpointKv;
  late _InMemoryPrefsKv prefsKv;
  late LocalStepCheckpointStore checkpointStore;
  late LocalStepTrackingPreferencesStore prefsStore;
  late _FakeStepSensorSource sensorSource;
  late _FakeStepsRepo stepsRepo;
  late AutomaticStepSyncCoordinator syncCoordinator;
  late DateTime fakeNow;
  late AutomaticStepTrackerController controller;

  setUp(() {
    fakeNow = DateTime(2026, 12, 28, 10, 0, 0);
    checkpointKv = _InMemoryCheckpointKv();
    prefsKv = _InMemoryPrefsKv();
    checkpointStore = LocalStepCheckpointStore(store: checkpointKv);
    prefsStore = LocalStepTrackingPreferencesStore(store: prefsKv);
    sensorSource = _FakeStepSensorSource();
    stepsRepo = _FakeStepsRepo();
    syncCoordinator = AutomaticStepSyncCoordinator(
      repository: stepsRepo,
      checkpointStore: checkpointStore,
      policy: const AutomaticStepSyncPolicy(
        stepThreshold: 25,
        debounceInterval: Duration(seconds: 30),
      ),
      clock: () => fakeNow,
    );
    controller = AutomaticStepTrackerController(
      sensorSource: sensorSource,
      preferencesStore: prefsStore,
      syncCoordinator: syncCoordinator,
      clock: () => fakeNow,
    );
  });

  tearDown(() async {
    controller.dispose();
    await sensorSource.close();
  });

  test(
    'does not start listening or request permission without explicit opt-in',
    () async {
      await controller.syncWithAuthSession(
        status: AuthSessionStatus.authenticated,
        userId: _ownerA,
        generation: 1,
      );

      expect(controller.snapshot.initialized, isTrue);
      expect(controller.snapshot.isEnabled, isFalse);
      expect(controller.snapshot.isListening, isFalse);
      expect(controller.snapshot.todaySteps, isNull);
      expect(sensorSource.startListeningCalls, 0);
      expect(sensorSource.requestPermissionCalls, 0);
    },
  );

  test(
    'restores opted-in owner checkpoint and guards duplicate init/listening',
    () async {
      await prefsStore.setEnabled(ownerUserId: _ownerA, enabled: true);
      await checkpointStore.save(
        DailyStepCheckpoint(
          ownerUserId: _ownerA,
          calendarDate: DateTime(2026, 12, 28),
          accumulatedSteps: 420,
          sensorKind: StepSensorKind.stepCounter,
          lastCounterValue: 5420,
          lastElapsedRealtimeMs: 50000,
          lastEventTimestamp: fakeNow.toUtc(),
          updatedAt: fakeNow.toUtc(),
          pendingSync: false,
        ),
      );

      await controller.syncWithAuthSession(
        status: AuthSessionStatus.authenticated,
        userId: _ownerA,
        generation: 1,
      );
      await controller.syncWithAuthSession(
        status: AuthSessionStatus.authenticated,
        userId: _ownerA,
        generation: 1,
      );

      expect(controller.snapshot.todaySteps, 420);
      expect(controller.snapshot.isEnabled, isTrue);
      expect(controller.snapshot.isListening, isTrue);
      expect(sensorSource.startListeningCalls, 1);
    },
  );

  test('explicit enable requests permission when denied and handles permanentlyDenied/unsupported', () async {
    sensorSource.permission = StepPermissionState.denied;
    sensorSource.permissionAfterRequest = StepPermissionState.granted;

    await controller.syncWithAuthSession(
      status: AuthSessionStatus.authenticated,
      userId: _ownerA,
      generation: 1,
    );
    await controller.enable();

    expect(sensorSource.requestPermissionCalls, 1);
    expect(controller.snapshot.isEnabled, isTrue);
    expect(controller.snapshot.isListening, isTrue);
    expect(controller.snapshot.status, StepTrackingStatus.listening);

    // Permanently denied exposes openAppSettings and does not request again.
    await controller.disable();
    sensorSource.permission = StepPermissionState.permanentlyDenied;
    sensorSource.requestPermissionCalls = 0;
    await controller.enable();
    expect(sensorSource.requestPermissionCalls, 0);
    expect(controller.snapshot.isListening, isFalse);
    expect(controller.snapshot.canOpenAppSettings, isTrue);
    expect(await controller.openAppSettings(), isTrue);
    expect(sensorSource.openAppSettingsCalls, 1);

    // Unsupported sensor surfaces unsupported status cleanly.
    await controller.disable();
    sensorSource.capabilities = const StepSensorCapabilities.unsupported();
    await controller.enable();
    expect(controller.snapshot.isListening, isFalse);
    expect(controller.snapshot.status, StepTrackingStatus.unsupported);
    expect(controller.snapshot.errorMessage, isNotNull);
  });

  test('accumulates sensor readings, persists checkpoints, and syncs via coordinator', () async {
    await controller.syncWithAuthSession(
      status: AuthSessionStatus.authenticated,
      userId: _ownerA,
      generation: 1,
    );
    await controller.enable();

    // First reading anchors baseline (never fabricates 0).
    sensorSource.emitReading(
      StepSensorReading(
        sensorKind: StepSensorKind.stepCounter,
        rawValue: 1000,
        timestamp: fakeNow,
        elapsedRealtimeMs: 10000,
      ),
    );
    await _flushMicrotasks();
    expect(controller.snapshot.todaySteps, isNull);
    expect(stepsRepo.saveForDateCalls, 0);

    // Second reading adds 30 steps -> hits threshold (25) and syncs remotely.
    sensorSource.emitReading(
      StepSensorReading(
        sensorKind: StepSensorKind.stepCounter,
        rawValue: 1030,
        timestamp: fakeNow.add(const Duration(seconds: 10)),
        elapsedRealtimeMs: 20000,
      ),
    );
    await _flushMicrotasks();
    expect(controller.snapshot.todaySteps, 30);
    expect(stepsRepo.saveForDateCalls, 1);
    expect(stepsRepo.savedDrafts.single.source, StepRecordingSource.device);
  });

  test('disable clears counter anchor so steps walked while disabled are not counted on re-enable', () async {
    await controller.syncWithAuthSession(
      status: AuthSessionStatus.authenticated,
      userId: _ownerA,
      generation: 1,
    );
    await controller.enable();

    sensorSource.emitReading(
      StepSensorReading(
        sensorKind: StepSensorKind.stepCounter,
        rawValue: 2000,
        timestamp: fakeNow,
        elapsedRealtimeMs: 10000,
      ),
    );
    sensorSource.emitReading(
      StepSensorReading(
        sensorKind: StepSensorKind.stepCounter,
        rawValue: 2050,
        timestamp: fakeNow.add(const Duration(seconds: 15)),
        elapsedRealtimeMs: 25000,
      ),
    );
    await _flushMicrotasks();
    expect(controller.snapshot.todaySteps, 50);

    await controller.disable();
    expect(controller.snapshot.isEnabled, isFalse);
    expect(controller.snapshot.isListening, isFalse);
    expect(sensorSource.stopListeningCalls, greaterThanOrEqualTo(1));

    // User walks 500 steps while tracking is disabled -> re-enable anchors at 2550.
    await controller.enable();
    sensorSource.emitReading(
      StepSensorReading(
        sensorKind: StepSensorKind.stepCounter,
        rawValue: 2550,
        timestamp: fakeNow.add(const Duration(minutes: 5)),
        elapsedRealtimeMs: 310000,
      ),
    );
    await _flushMicrotasks();
    expect(controller.snapshot.todaySteps, 50);

    // Subsequent 10 steps add only 10 -> total 60.
    sensorSource.emitReading(
      StepSensorReading(
        sensorKind: StepSensorKind.stepCounter,
        rawValue: 2560,
        timestamp: fakeNow.add(const Duration(minutes: 6)),
        elapsedRealtimeMs: 370000,
      ),
    );
    await _flushMicrotasks();
    expect(controller.snapshot.todaySteps, 60);
  });

  test(
    'sensor stream error stops listening honestly and refresh recovers',
    () async {
      await controller.syncWithAuthSession(
        status: AuthSessionStatus.authenticated,
        userId: _ownerA,
        generation: 1,
      );
      await controller.enable();
      expect(controller.snapshot.isListening, isTrue);

      sensorSource.emitError(StateError('sensor dropped'));
      await _flushMicrotasks();
      expect(controller.snapshot.isListening, isFalse);
      expect(controller.snapshot.status, StepTrackingStatus.error);
      expect(controller.snapshot.errorMessage, isNotNull);

      await controller.refreshCapabilities();
      expect(controller.snapshot.isListening, isTrue);
      expect(controller.snapshot.status, StepTrackingStatus.listening);
      expect(controller.snapshot.errorMessage, isNull);
    },
  );

  test('lifecycle pause stops listening and flushes; resume rechecks permission granted in settings', () async {
    await controller.syncWithAuthSession(
      status: AuthSessionStatus.authenticated,
      userId: _ownerA,
      generation: 1,
    );
    await controller.enable();

    sensorSource.emitReading(
      StepSensorReading(
        sensorKind: StepSensorKind.stepCounter,
        rawValue: 3000,
        timestamp: fakeNow,
        elapsedRealtimeMs: 1000,
      ),
    );
    sensorSource.emitReading(
      StepSensorReading(
        sensorKind: StepSensorKind.stepCounter,
        rawValue: 3010,
        timestamp: fakeNow.add(const Duration(seconds: 5)),
        elapsedRealtimeMs: 6000,
      ),
    );
    await _flushMicrotasks();
    expect(stepsRepo.saveForDateCalls, 0);

    await controller.setForeground(false);
    expect(controller.snapshot.isListening, isFalse);
    expect(controller.snapshot.isForeground, isFalse);
    expect(stepsRepo.saveForDateCalls, 1);

    // Simulate permission revoked then restored in Settings before resuming.
    sensorSource.permission = StepPermissionState.permanentlyDenied;
    await controller.setForeground(true);
    expect(controller.snapshot.isListening, isFalse);
    expect(controller.snapshot.canOpenAppSettings, isTrue);

    await controller.setForeground(false);
    sensorSource.permission = StepPermissionState.granted;
    await controller.setForeground(true);
    expect(controller.snapshot.isListening, isTrue);
    expect(controller.snapshot.status, StepTrackingStatus.listening);
  });

  test('date rollover flushes yesterday pending sync and resets today cleanly without zero write', () async {
    await prefsStore.setEnabled(ownerUserId: _ownerA, enabled: true);
    final yesterday = DateTime(2026, 12, 27);
    await checkpointStore.save(
      DailyStepCheckpoint(
        ownerUserId: _ownerA,
        calendarDate: yesterday,
        accumulatedSteps: 18,
        sensorKind: StepSensorKind.stepCounter,
        lastCounterValue: 5018,
        lastElapsedRealtimeMs: 10000,
        lastEventTimestamp: DateTime.utc(2026, 12, 27, 23, 55),
        updatedAt: DateTime.utc(2026, 12, 27, 23, 55),
        pendingSync: true,
      ),
    );

    await controller.syncWithAuthSession(
      status: AuthSessionStatus.authenticated,
      userId: _ownerA,
      generation: 1,
    );

    expect(stepsRepo.saveForDateCalls, 1);
    expect(
      stepsRepo.savedDrafts.single.calendarDate,
      stepsCalendarDate(yesterday),
    );
    expect(stepsRepo.savedDrafts.single.stepCount, 18);
    expect(controller.snapshot.activeDate, stepsCalendarDate(fakeNow));
    expect(controller.snapshot.todaySteps, isNull);
  });

  test('auth sign-out stops listening, clears visible state, and never writes after sign-out', () async {
    final fakeAuth = FakeAuthRepository(
      initialStatus: AuthSessionStatus.authenticated,
      initialUserId: _ownerA,
    );
    final authController = AuthSessionController(fakeAuth);
    addTearDown(authController.dispose);
    addTearDown(() => fakeAuth.changes.close());

    controller.bindAuthController(authController);
    await authController.start();
    await _flushMicrotasks();
    await controller.enable();
    await _flushMicrotasks();

    sensorSource.emitReading(
      StepSensorReading(
        sensorKind: StepSensorKind.stepCounter,
        rawValue: 100,
        timestamp: fakeNow,
        elapsedRealtimeMs: 1000,
      ),
    );
    sensorSource.emitReading(
      StepSensorReading(
        sensorKind: StepSensorKind.stepCounter,
        rawValue: 112,
        timestamp: fakeNow.add(const Duration(seconds: 5)),
        elapsedRealtimeMs: 6000,
      ),
    );
    await _flushMicrotasks();
    expect(controller.snapshot.todaySteps, 12);
    expect(stepsRepo.saveForDateCalls, 0);

    // Sign out must clear snapshot and must NOT flush pending writes afterward.
    fakeAuth.emitSession(AuthSessionStatus.unauthenticated);
    await _flushMicrotasks();
    expect(controller.snapshot.ownerUserId, isNull);
    expect(controller.snapshot.todaySteps, isNull);
    expect(controller.snapshot.isListening, isFalse);
    expect(stepsRepo.saveForDateCalls, 0);
  });

  test(
    'rejects stale async auth init completions after account switch',
    () async {
      final gate = Completer<void>();
      prefsKv.readGate = gate;

      final initA = controller.syncWithAuthSession(
        status: AuthSessionStatus.authenticated,
        userId: _ownerA,
        generation: 1,
      );
      await _flushMicrotasks();

      // Switch immediately to Owner B while Owner A preference read is pending.
      prefsKv.readGate = null;
      await controller.syncWithAuthSession(
        status: AuthSessionStatus.authenticated,
        userId: _ownerB,
        generation: 2,
      );
      gate.complete();
      await initA;
      await _flushMicrotasks();

      expect(controller.snapshot.ownerUserId, _ownerB);
      expect(controller.snapshot.initialized, isTrue);
    },
  );

  test('manual save re-anchors baseline and manual delete resets without resurrecting steps', () async {
    await controller.syncWithAuthSession(
      status: AuthSessionStatus.authenticated,
      userId: _ownerA,
      generation: 1,
    );
    await controller.enable();

    sensorSource.emitReading(
      StepSensorReading(
        sensorKind: StepSensorKind.stepCounter,
        rawValue: 1000,
        timestamp: fakeNow,
        elapsedRealtimeMs: 10000,
      ),
    );
    sensorSource.emitReading(
      StepSensorReading(
        sensorKind: StepSensorKind.stepCounter,
        rawValue: 1040,
        timestamp: fakeNow.add(const Duration(seconds: 10)),
        elapsedRealtimeMs: 20000,
      ),
    );
    await _flushMicrotasks();
    expect(controller.snapshot.todaySteps, 40);

    // Manual edit overrides today's total to 3,500.
    final manual = stepsRepo.seed(
      owner: _ownerA,
      date: fakeNow,
      id: stepsRepo.records.values.single.id,
      steps: 3500,
      source: StepRecordingSource.manual,
      updatedAt: stepsRepo.serverClock.add(const Duration(minutes: 2)),
    );
    await controller.notifyManualSaveSucceeded(manual);
    expect(controller.snapshot.todaySteps, 3500);
    expect(controller.snapshot.isManualBaseline, isTrue);

    // Next sensor reading re-anchors (+0), then +25 adds only new steps (3,525).
    sensorSource.emitReading(
      StepSensorReading(
        sensorKind: StepSensorKind.stepCounter,
        rawValue: 1045,
        timestamp: fakeNow.add(const Duration(minutes: 3)),
        elapsedRealtimeMs: 190000,
      ),
    );
    await _flushMicrotasks();
    expect(controller.snapshot.todaySteps, 3500);

    sensorSource.emitReading(
      StepSensorReading(
        sensorKind: StepSensorKind.stepCounter,
        rawValue: 1070,
        timestamp: fakeNow.add(const Duration(minutes: 4)),
        elapsedRealtimeMs: 250000,
      ),
    );
    await _flushMicrotasks();
    expect(controller.snapshot.todaySteps, 3525);

    // Manual deletion resets snapshot cleanly without fabricating 0.
    await controller.notifyManualDeleteSucceeded(
      ownerUserId: _ownerA,
      calendarDate: fakeNow,
    );
    expect(controller.snapshot.todaySteps, isNull);
  });

  test('dispose is idempotent', () {
    controller.dispose();
    expect(() => controller.dispose(), returnsNormally);
  });

  test('failed pending rollover during auth restore preserves checkpoint across repeated retries until sync succeeds', () async {
    await prefsStore.setEnabled(ownerUserId: _ownerA, enabled: true);
    final yesterday = DateTime(2026, 12, 27);
    final pendingYesterday = DailyStepCheckpoint(
      ownerUserId: _ownerA,
      calendarDate: yesterday,
      accumulatedSteps: 18,
      sensorKind: StepSensorKind.stepCounter,
      lastCounterValue: 5018,
      lastElapsedRealtimeMs: 10000,
      lastEventTimestamp: DateTime.utc(2026, 12, 27, 23, 55),
      updatedAt: DateTime.utc(2026, 12, 27, 23, 55),
      pendingSync: true,
    );
    await checkpointStore.save(pendingYesterday);
    stepsRepo.saveFailure = DailyStepsFailureKind.unavailable;

    // 1. Initial auth restore encounters failed flush -> preserves checkpoint & pauses tracking.
    await controller.syncWithAuthSession(
      status: AuthSessionStatus.authenticated,
      userId: _ownerA,
      generation: 1,
    );
    expect(controller.snapshot.isRolloverBlocked, isTrue);
    expect(controller.snapshot.hasPendingSync, isTrue);
    expect(
      controller.snapshot.pendingPriorDayDate,
      stepsCalendarDate(yesterday),
    );
    expect(controller.snapshot.pendingPriorDaySteps, 18);
    expect(controller.snapshot.todaySteps, isNull);
    expect(controller.snapshot.isListening, isFalse);
    expect(controller.snapshot.errorMessage, contains('18'));
    expect(controller.snapshot.errorMessage, contains('2026-12-27'));
    expect(sensorSource.startListeningCalls, 0);

    final afterFirstFail = (await checkpointStore.load(
      ownerUserId: _ownerA,
    ) as StepCheckpointStoreSuccess<DailyStepCheckpoint?>).value;
    expect(afterFirstFail, pendingYesterday);

    // 2. Repeated rollover attempts while still offline must NOT overwrite pending data.
    await controller.refreshCapabilities();
    await controller.enable();
    await controller.setForeground(true);
    expect(controller.snapshot.isRolloverBlocked, isTrue);
    expect(controller.snapshot.hasPendingSync, isTrue);
    expect(controller.snapshot.isListening, isFalse);
    expect(controller.snapshot.errorMessage, contains('18'));
    expect(sensorSource.startListeningCalls, 0);

    final afterRepeatedAttempts = (await checkpointStore.load(
      ownerUserId: _ownerA,
    ) as StepCheckpointStoreSuccess<DailyStepCheckpoint?>).value;
    expect(afterRepeatedAttempts, pendingYesterday);

    // 3. Network recovers -> successful retry flushes yesterday, clears block, and resumes listening.
    stepsRepo.saveFailure = null;
    await controller.refreshCapabilities();
    expect(controller.snapshot.isRolloverBlocked, isFalse);
    expect(controller.snapshot.hasPendingSync, isFalse);
    expect(controller.snapshot.pendingPriorDayDate, isNull);
    expect(controller.snapshot.pendingPriorDaySteps, isNull);
    expect(controller.snapshot.errorMessage, isNull);
    expect(controller.snapshot.isListening, isTrue);
    expect(controller.snapshot.activeDate, stepsCalendarDate(fakeNow));
    expect(controller.snapshot.todaySteps, isNull);
    expect(
      stepsRepo.savedDrafts.last.calendarDate,
      stepsCalendarDate(yesterday),
    );
    expect(stepsRepo.savedDrafts.last.stepCount, 18);

    // 4. First counter reading on today anchors at 0 with NO spurious 0-step remote write.
    final savesAfterFlush = stepsRepo.saveForDateCalls;
    sensorSource.emitReading(
      StepSensorReading(
        sensorKind: StepSensorKind.stepCounter,
        rawValue: 5200,
        timestamp: fakeNow,
        elapsedRealtimeMs: 86400000,
      ),
    );
    await _flushMicrotasks();
    expect(stepsRepo.saveForDateCalls, savesAfterFlush);
    expect(controller.snapshot.todaySteps, isNull);

    // Subsequent walking counts only today's new delta (25 -> syncs today).
    sensorSource.emitReading(
      StepSensorReading(
        sensorKind: StepSensorKind.stepCounter,
        rawValue: 5225,
        timestamp: fakeNow.add(const Duration(seconds: 15)),
        elapsedRealtimeMs: 86415000,
      ),
    );
    await _flushMicrotasks();
    expect(controller.snapshot.todaySteps, 25);
    expect(stepsRepo.savedDrafts.last.calendarDate, stepsCalendarDate(fakeNow));
    expect(stepsRepo.savedDrafts.last.stepCount, 25);
  });

  test('failed pending rollover triggered by midnight sensor reading stops listening and preserves yesterday', () async {
    fakeNow = DateTime(2026, 12, 27, 23, 58, 0);
    await controller.syncWithAuthSession(
      status: AuthSessionStatus.authenticated,
      userId: _ownerA,
      generation: 1,
    );
    await controller.enable();

    sensorSource.emitReading(
      StepSensorReading(
        sensorKind: StepSensorKind.stepCounter,
        rawValue: 4000,
        timestamp: fakeNow,
        elapsedRealtimeMs: 1000,
      ),
    );
    sensorSource.emitReading(
      StepSensorReading(
        sensorKind: StepSensorKind.stepCounter,
        rawValue: 4014,
        timestamp: fakeNow.add(const Duration(seconds: 10)),
        elapsedRealtimeMs: 11000,
      ),
    );
    await _flushMicrotasks();
    expect(controller.snapshot.todaySteps, 14);
    expect(controller.snapshot.hasPendingSync, isTrue);
    expect(stepsRepo.saveForDateCalls, 0);

    // Cross midnight while offline -> reading triggers rollover flush failure.
    stepsRepo.saveFailure = DailyStepsFailureKind.unavailable;
    final afterMidnight = DateTime(2026, 12, 28, 0, 2, 0);
    fakeNow = afterMidnight;
    sensorSource.emitReading(
      StepSensorReading(
        sensorKind: StepSensorKind.stepCounter,
        rawValue: 4030,
        timestamp: afterMidnight,
        elapsedRealtimeMs: 251000,
      ),
    );
    await _flushMicrotasks();

    expect(controller.snapshot.isRolloverBlocked, isTrue);
    expect(controller.snapshot.hasPendingSync, isTrue);
    expect(
      controller.snapshot.pendingPriorDayDate,
      stepsCalendarDate(DateTime(2026, 12, 27)),
    );
    expect(controller.snapshot.pendingPriorDaySteps, 14);
    expect(controller.snapshot.todaySteps, isNull);
    expect(controller.snapshot.isListening, isFalse);
    expect(controller.snapshot.errorMessage, contains('14'));

    final preserved = (await checkpointStore.load(
      ownerUserId: _ownerA,
    ) as StepCheckpointStoreSuccess<DailyStepCheckpoint?>).value;
    expect(preserved?.calendarDate, stepsCalendarDate(DateTime(2026, 12, 27)));
    expect(preserved?.accumulatedSteps, 14);
    expect(preserved?.pendingSync, isTrue);

    // Retry after reconnection finishes yesterday's sync and resumes cleanly.
    stepsRepo.saveFailure = null;
    await controller.refreshCapabilities();
    expect(controller.snapshot.isRolloverBlocked, isFalse);
    expect(controller.snapshot.isListening, isTrue);
    expect(
      stepsRepo.savedDrafts.last.calendarDate,
      stepsCalendarDate(DateTime(2026, 12, 27)),
    );
    expect(stepsRepo.savedDrafts.last.stepCount, 14);

    // First reading on Dec 28 anchors without a spurious 0-step remote write.
    final savesBeforeAnchor = stepsRepo.saveForDateCalls;
    sensorSource.emitReading(
      StepSensorReading(
        sensorKind: StepSensorKind.stepCounter,
        rawValue: 4050,
        timestamp: afterMidnight.add(const Duration(minutes: 1)),
        elapsedRealtimeMs: 311000,
      ),
    );
    await _flushMicrotasks();
    expect(stepsRepo.saveForDateCalls, savesBeforeAnchor);
    expect(controller.snapshot.todaySteps, isNull);
  });

  test('account switching preserves Owner A pending prior-day checkpoint without exposing it to Owner B', () async {
    final yesterday = DateTime(2026, 12, 27);
    final pendingOwnerA = DailyStepCheckpoint(
      ownerUserId: _ownerA,
      calendarDate: yesterday,
      accumulatedSteps: 21,
      sensorKind: StepSensorKind.stepCounter,
      lastCounterValue: 7021,
      lastElapsedRealtimeMs: 50000,
      lastEventTimestamp: DateTime.utc(2026, 12, 27, 23, 50),
      updatedAt: DateTime.utc(2026, 12, 27, 23, 50),
      pendingSync: true,
    );
    await prefsStore.setEnabled(ownerUserId: _ownerA, enabled: true);
    await checkpointStore.save(pendingOwnerA);

    // Owner A hits offline rollover failure.
    stepsRepo.saveFailure = DailyStepsFailureKind.unavailable;
    await controller.syncWithAuthSession(
      status: AuthSessionStatus.authenticated,
      userId: _ownerA,
      generation: 1,
    );
    expect(controller.snapshot.isRolloverBlocked, isTrue);
    expect(controller.snapshot.pendingPriorDaySteps, 21);

    // Switch to Owner B (online) -> must NOT inherit Owner A pending state or block Owner B.
    stepsRepo.saveFailure = null;
    stepsRepo.activeOwner = _ownerB;
    await controller.syncWithAuthSession(
      status: AuthSessionStatus.authenticated,
      userId: _ownerB,
      generation: 2,
    );
    expect(controller.snapshot.ownerUserId, _ownerB);
    expect(controller.snapshot.isRolloverBlocked, isFalse);
    expect(controller.snapshot.hasPendingSync, isFalse);
    expect(controller.snapshot.pendingPriorDayDate, isNull);
    expect(controller.snapshot.pendingPriorDaySteps, isNull);
    expect(controller.snapshot.errorMessage, isNull);

    // Owner B enables tracking and syncs today's steps -> Owner A checkpoint untouched.
    await controller.enable();
    sensorSource.emitReading(
      StepSensorReading(
        sensorKind: StepSensorKind.stepCounter,
        rawValue: 9000,
        timestamp: fakeNow,
        elapsedRealtimeMs: 1000,
      ),
    );
    sensorSource.emitReading(
      StepSensorReading(
        sensorKind: StepSensorKind.stepCounter,
        rawValue: 9030,
        timestamp: fakeNow.add(const Duration(seconds: 10)),
        elapsedRealtimeMs: 11000,
      ),
    );
    await _flushMicrotasks();
    expect(controller.snapshot.todaySteps, 30);

    final stillPreservedOwnerA = (await checkpointStore.load(
      ownerUserId: _ownerA,
    ) as StepCheckpointStoreSuccess<DailyStepCheckpoint?>).value;
    expect(stillPreservedOwnerA, pendingOwnerA);

    // Switch back to Owner A (now online) -> flushes Owner A's 21 steps from yesterday cleanly.
    stepsRepo.activeOwner = _ownerA;
    await controller.syncWithAuthSession(
      status: AuthSessionStatus.authenticated,
      userId: _ownerA,
      generation: 3,
    );
    expect(controller.snapshot.ownerUserId, _ownerA);
    expect(controller.snapshot.isRolloverBlocked, isFalse);
    expect(controller.snapshot.hasPendingSync, isFalse);
    expect(controller.snapshot.isListening, isTrue);
    expect(
      stepsRepo.savedDrafts.last.calendarDate,
      stepsCalendarDate(yesterday),
    );
    expect(stepsRepo.savedDrafts.last.stepCount, 21);
  });

  test('manual edit on blocked prior day remains authoritative and unblocks rollover', () async {
    final yesterday = DateTime(2026, 12, 27);
    await prefsStore.setEnabled(ownerUserId: _ownerA, enabled: true);
    await checkpointStore.save(
      DailyStepCheckpoint(
        ownerUserId: _ownerA,
        calendarDate: yesterday,
        accumulatedSteps: 19,
        sensorKind: StepSensorKind.stepCounter,
        lastCounterValue: 5019,
        lastElapsedRealtimeMs: 10000,
        lastEventTimestamp: DateTime.utc(2026, 12, 27, 23, 55),
        updatedAt: DateTime.utc(2026, 12, 27, 23, 55),
        pendingSync: true,
      ),
    );
    stepsRepo.saveFailure = DailyStepsFailureKind.unavailable;

    await controller.syncWithAuthSession(
      status: AuthSessionStatus.authenticated,
      userId: _ownerA,
      generation: 1,
    );
    expect(controller.snapshot.isRolloverBlocked, isTrue);

    final manualYesterday = stepsRepo.seed(
      owner: _ownerA,
      date: yesterday,
      steps: 4200,
      source: StepRecordingSource.manual,
      updatedAt: DateTime.utc(2026, 12, 28, 10, 5),
    );
    await controller.notifyManualSaveSucceeded(manualYesterday);

    expect(controller.snapshot.isRolloverBlocked, isFalse);
    expect(controller.snapshot.hasPendingSync, isFalse);
    expect(controller.snapshot.errorMessage, isNull);
    expect(controller.snapshot.todaySteps, isNull);

    // Refresh resumes tracking cleanly on today without overwriting yesterday's manual row.
    stepsRepo.saveFailure = null;
    await controller.refreshCapabilities();
    expect(controller.snapshot.isListening, isTrue);
    final remoteYesterday = (await stepsRepo.getForDate(
      yesterday,
    ) as DailyStepsSuccess<DailyStepRecord?>).value;
    expect(remoteYesterday?.stepCount, 4200);
    expect(remoteYesterday?.source, StepRecordingSource.manual);
  });

  group('lifecycle transition race protection', () {
    test(
      'paused transition cannot overwrite a newer resumed snapshot',
      () async {
        await controller.syncWithAuthSession(
          status: AuthSessionStatus.authenticated,
          userId: _ownerA,
          generation: 1,
        );
        await controller.enable();
        expect(controller.snapshot.isForeground, isTrue);
        expect(controller.snapshot.isListening, isTrue);

        final stopGate = Completer<void>();
        sensorSource.onStopListening = () => stopGate.future;
        final snapshots = <AutomaticStepTrackingSnapshot>[];
        controller.addListener(() => snapshots.add(controller.snapshot));

        final pausedFuture = controller.setForeground(false);
        await _flushMicrotasks();
        expect(stopGate.isCompleted, isFalse);

        sensorSource.onStopListening = null;
        final resumedFuture = controller.setForeground(true);
        await resumedFuture;
        expect(controller.snapshot.isForeground, isTrue);
        expect(controller.snapshot.isListening, isTrue);

        final countBeforeStaleStop = snapshots.length;
        final savesBeforeStaleStop = stepsRepo.saveForDateCalls;
        stopGate.complete();
        await pausedFuture;
        await _flushMicrotasks();

        expect(controller.snapshot.isForeground, isTrue);
        expect(controller.snapshot.isListening, isTrue);
        expect(snapshots.length, countBeforeStaleStop);
        expect(stepsRepo.saveForDateCalls, savesBeforeStaleStop);
      },
    );

    test('older inactive and paused operations cannot overwrite a newer resumed state', () async {
      await controller.syncWithAuthSession(
        status: AuthSessionStatus.authenticated,
        userId: _ownerA,
        generation: 1,
      );
      await controller.enable();

      final stopGates = <Completer<void>>[Completer<void>(), Completer<void>()];
      var stopIndex = 0;
      sensorSource.onStopListening = () {
        if (stopIndex < stopGates.length) {
          return stopGates[stopIndex++].future;
        }
        return Future<void>.value();
      };

      final inactiveFuture = controller.setForeground(false);
      final pausedFuture = controller.setForeground(false);
      await _flushMicrotasks();
      expect(stopIndex, 2);

      final resumedFuture = controller.setForeground(true);
      await resumedFuture;
      expect(controller.snapshot.isForeground, isTrue);
      expect(controller.snapshot.isListening, isTrue);

      final foregroundSnapshots = <bool>[];
      controller.addListener(
        () => foregroundSnapshots.add(controller.snapshot.isForeground),
      );

      stopGates[0].complete();
      await inactiveFuture;
      stopGates[1].complete();
      await pausedFuture;
      await _flushMicrotasks();

      expect(controller.snapshot.isForeground, isTrue);
      expect(controller.snapshot.isListening, isTrue);
      expect(foregroundSnapshots, isEmpty);
    });

    test('rapid false -> true -> false preserves the final background state and stops obsolete start', () async {
      await controller.syncWithAuthSession(
        status: AuthSessionStatus.authenticated,
        userId: _ownerA,
        generation: 1,
      );
      await controller.enable();
      // Start from a paused state (isEnabled: true, isListening: false) so the
      // overlapping middle resume actually enters startListening().
      await controller.setForeground(false);
      expect(controller.snapshot.isEnabled, isTrue);
      expect(controller.snapshot.isListening, isFalse);

      final firstStopGate = Completer<void>();
      final startGate = Completer<void>();
      final secondStopGate = Completer<void>();
      var stopCalls = 0;
      sensorSource.onStopListening = () {
        stopCalls++;
        if (stopCalls == 1) return firstStopGate.future;
        if (stopCalls == 2) return secondStopGate.future;
        return Future<void>.value();
      };
      sensorSource.onStartListening = () => startGate.future;

      final firstFalse = controller.setForeground(false);
      await _flushMicrotasks();

      final middleTrue = controller.setForeground(true);
      await _flushMicrotasks();
      expect(sensorSource.startListeningCalls, 2);

      final finalFalse = controller.setForeground(false);
      await _flushMicrotasks();

      // Completing the obsolete first false must not publish or flush.
      final snapshotsDuringStale = <AutomaticStepTrackingSnapshot>[];
      controller.addListener(
        () => snapshotsDuringStale.add(controller.snapshot),
      );
      firstStopGate.complete();
      await firstFalse;
      await _flushMicrotasks();
      expect(snapshotsDuringStale, isEmpty);

      // Completing the obsolete startListening must clean up via stopListening
      // and must NOT publish isListening: true or isForeground: true.
      final stopsBeforeObsoleteStart = sensorSource.stopListeningCalls;
      startGate.complete();
      await middleTrue;
      await _flushMicrotasks();
      expect(
        sensorSource.stopListeningCalls,
        greaterThan(stopsBeforeObsoleteStart),
      );
      expect(controller.snapshot.isListening, isFalse);

      // Completing the final false publishes the latest background state.
      secondStopGate.complete();
      await finalFalse;
      await _flushMicrotasks();
      expect(controller.snapshot.isForeground, isFalse);
      expect(controller.snapshot.isListening, isFalse);
    });

    test(
      'latest transition completes required sensor start and stop behavior',
      () async {
        await controller.syncWithAuthSession(
          status: AuthSessionStatus.authenticated,
          userId: _ownerA,
          generation: 1,
        );
        await controller.enable();
        expect(sensorSource.startListeningCalls, 1);

        final capabilitiesGate = Completer<void>();
        final stopGate = Completer<void>();
        sensorSource.onStopListening = () => stopGate.future;

        // Supersede false -> true while true is awaiting capabilities.
        final firstFalse = controller.setForeground(false);
        await _flushMicrotasks();
        sensorSource.capabilitiesGate = capabilitiesGate;
        final supersededTrue = controller.setForeground(true);
        await _flushMicrotasks();

        sensorSource.capabilitiesGate = null;
        sensorSource.onStopListening = null;
        final finalFalse = controller.setForeground(false);
        capabilitiesGate.complete();
        stopGate.complete();
        await Future.wait(<Future<void>>[
          firstFalse,
          supersededTrue,
          finalFalse,
        ]);
        await _flushMicrotasks();

        expect(controller.snapshot.isForeground, isFalse);
        expect(controller.snapshot.isListening, isFalse);
        expect(sensorSource.startListeningCalls, 1);

        // A subsequent genuine resume completes startListening and tracks readings once.
        await controller.setForeground(true);
        await _flushMicrotasks();
        expect(controller.snapshot.isForeground, isTrue);
        expect(controller.snapshot.isListening, isTrue);
        expect(sensorSource.startListeningCalls, 2);

        sensorSource.emitReading(
          StepSensorReading(
            sensorKind: StepSensorKind.stepCounter,
            rawValue: 100,
            timestamp: fakeNow,
            elapsedRealtimeMs: 1000,
          ),
        );
        sensorSource.emitReading(
          StepSensorReading(
            sensorKind: StepSensorKind.stepCounter,
            rawValue: 120,
            timestamp: fakeNow.add(const Duration(seconds: 5)),
            elapsedRealtimeMs: 6000,
          ),
        );
        await controller.waitForPendingReadings();
        expect(controller.snapshot.todaySteps, 20);
      },
    );

    test(
      'in-flight foreground transitions respect owner switch and disposal',
      () async {
        await controller.syncWithAuthSession(
          status: AuthSessionStatus.authenticated,
          userId: _ownerA,
          generation: 1,
        );
        await controller.enable();

        final stopGate = Completer<void>();
        sensorSource.onStopListening = () => stopGate.future;
        final stalePause = controller.setForeground(false);
        await _flushMicrotasks();

        // Switch owner A -> B before the stale pause finishes.
        sensorSource.onStopListening = null;
        stepsRepo.activeOwner = _ownerB;
        await controller.syncWithAuthSession(
          status: AuthSessionStatus.authenticated,
          userId: _ownerB,
          generation: 2,
        );
        await controller.setForeground(true);
        expect(controller.snapshot.ownerUserId, _ownerB);
        expect(controller.snapshot.isForeground, isTrue);

        final ownerBEvents = <AutomaticStepTrackingSnapshot>[];
        void ownerBListener() => ownerBEvents.add(controller.snapshot);
        controller.addListener(ownerBListener);
        stopGate.complete();
        await stalePause;
        await _flushMicrotasks();
        controller.removeListener(ownerBListener);
        expect(controller.snapshot.ownerUserId, _ownerB);
        expect(controller.snapshot.isForeground, isTrue);
        expect(ownerBEvents, isEmpty);

        // Dispose while a foreground transition is awaiting capabilities.
        await controller.enable();
        final disposeGate = Completer<void>();
        sensorSource.capabilitiesGate = disposeGate;
        final pendingResume = controller.setForeground(false);
        await _flushMicrotasks();
        final pendingCapResume = controller.setForeground(true);
        await _flushMicrotasks();

        controller.dispose();
        disposeGate.complete();
        await pendingResume;
        await pendingCapResume;
        await _flushMicrotasks();
        expect(controller.snapshot.isListening, isFalse);
      },
    );

    test('repeated inactive and paused events remain safe without duplicate subscriptions', () async {
      await controller.syncWithAuthSession(
        status: AuthSessionStatus.authenticated,
        userId: _ownerA,
        generation: 1,
      );
      await controller.enable();

      final notifications = <AutomaticStepTrackingSnapshot>[];
      controller.addListener(() => notifications.add(controller.snapshot));

      await controller.setForeground(false);
      final stopsAfterFirst = sensorSource.stopListeningCalls;
      await controller.setForeground(false);
      await controller.setForeground(false);
      expect(controller.snapshot.isForeground, isFalse);
      expect(controller.snapshot.isListening, isFalse);
      expect(notifications, isNotEmpty);
      expect(
        notifications.every((s) => !s.isForeground && !s.isListening),
        isTrue,
      );
      expect(
        sensorSource.stopListeningCalls,
        greaterThanOrEqualTo(stopsAfterFirst),
      );

      await controller.setForeground(true);
      await controller.setForeground(true);
      expect(controller.snapshot.isForeground, isTrue);
      expect(controller.snapshot.isListening, isTrue);
      expect(sensorSource.startListeningCalls, 2);

      // Single stream subscription: +15 emits exactly 15 steps.
      sensorSource.emitReading(
        StepSensorReading(
          sensorKind: StepSensorKind.stepCounter,
          rawValue: 200,
          timestamp: fakeNow,
          elapsedRealtimeMs: 1000,
        ),
      );
      sensorSource.emitReading(
        StepSensorReading(
          sensorKind: StepSensorKind.stepCounter,
          rawValue: 215,
          timestamp: fakeNow.add(const Duration(seconds: 5)),
          elapsedRealtimeMs: 6000,
        ),
      );
      await controller.waitForPendingReadings();
      expect(controller.snapshot.todaySteps, 15);
    });
  });

  group('durable queue unblocked multi-day rollover', () {
    late _InMemoryQueueKv queueKv;
    late LocalStepSyncQueueStore queueStore;
    late AutomaticStepSyncCoordinator queuedSyncCoordinator;
    late AutomaticStepTrackerController queuedController;

    setUp(() {
      queueKv = _InMemoryQueueKv();
      queueStore = LocalStepSyncQueueStore(store: queueKv);
      queuedSyncCoordinator = AutomaticStepSyncCoordinator(
        repository: stepsRepo,
        checkpointStore: checkpointStore,
        syncQueueStore: queueStore,
        policy: const AutomaticStepSyncPolicy(
          stepThreshold: 25,
          debounceInterval: Duration(seconds: 30),
        ),
        clock: () => fakeNow,
      );
      queuedController = AutomaticStepTrackerController(
        sensorSource: sensorSource,
        preferencesStore: prefsStore,
        syncCoordinator: queuedSyncCoordinator,
        clock: () => fakeNow,
      );
    });

    tearDown(() {
      queuedController.dispose();
    });

    test('cold start after offline day change queues prior day, keeps tracking unblocked, and clears hasPendingPriorDayBlock', () async {
      final yesterday = DateTime(fakeNow.year, fakeNow.month, fakeNow.day - 1);
      await prefsStore.setEnabled(ownerUserId: _ownerA, enabled: true);
      await checkpointStore.save(
        DailyStepCheckpoint(
          ownerUserId: _ownerA,
          calendarDate: yesterday,
          accumulatedSteps: 1350,
          sensorKind: StepSensorKind.stepCounter,
          lastCounterValue: 5350,
          lastElapsedRealtimeMs: 60000,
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
      );

      stepsRepo.saveFailure = DailyStepsFailureKind.unavailable;
      await queuedController.syncWithAuthSession(
        status: AuthSessionStatus.authenticated,
        userId: _ownerA,
        generation: 1,
      );

      expect(queuedController.snapshot.isRolloverBlocked, isFalse);
      expect(queuedController.snapshot.pendingPriorDayDate, isNull);
      expect(queuedController.snapshot.hasPendingSync, isTrue);
      expect(queuedController.snapshot.isListening, isTrue);
      expect(queuedSyncCoordinator.pendingBatchCount, 1);
      expect(
        queuedSyncCoordinator.pendingBatches.single.calendarDate,
        stepsCalendarDate(yesterday),
      );
      expect(queuedSyncCoordinator.pendingBatches.single.targetStepCount, 1350);
      expect(sensorSource.bootRestoreSyncCalls, isNotEmpty);
      expect(
        sensorSource.bootRestoreSyncCalls.last.hasPendingPriorDayBlock,
        isFalse,
      );

      // New-day steps accumulate cleanly while still offline.
      sensorSource.emitReading(
        StepSensorReading(
          sensorKind: StepSensorKind.stepCounter,
          rawValue: 5400,
          timestamp: fakeNow,
          elapsedRealtimeMs: 100000,
        ),
      );
      sensorSource.emitReading(
        StepSensorReading(
          sensorKind: StepSensorKind.stepCounter,
          rawValue: 5460,
          timestamp: fakeNow.add(const Duration(seconds: 10)),
          elapsedRealtimeMs: 110000,
        ),
      );
      await queuedController.waitForPendingReadings();

      expect(queuedController.snapshot.todaySteps, 60);
      expect(queuedController.snapshot.isRolloverBlocked, isFalse);
      expect(queuedSyncCoordinator.pendingBatchCount, 2);

      // Connectivity returns after backoff elapses -> refreshCapabilities drains Day 1 then Day 2 chronologically.
      fakeNow = fakeNow.add(const Duration(seconds: 10));
      stepsRepo.saveFailure = null;
      stepsRepo.savedDrafts.clear();
      await queuedController.refreshCapabilities();

      expect(queuedSyncCoordinator.pendingBatches, isEmpty);
      expect(queuedController.snapshot.hasPendingSync, isFalse);
      expect(
        stepsRepo.savedDrafts
            .map((d) => '${formatStepsDate(d.calendarDate)}:${d.stepCount}')
            .toList(),
        [
          '${formatStepsDate(yesterday)}:1350',
          '${formatStepsDate(fakeNow)}:60',
        ],
      );
    });

    test('live midnight rollover across multiple offline days continues tracking without blocking', () async {
      await queuedController.syncWithAuthSession(
        status: AuthSessionStatus.authenticated,
        userId: _ownerA,
        generation: 1,
      );
      await queuedController.enable();
      stepsRepo.saveFailure = DailyStepsFailureKind.unavailable;

      final day1 = fakeNow;
      final day2 = DateTime(day1.year, day1.month, day1.day + 1, 8, 0);
      final day3 = DateTime(day1.year, day1.month, day1.day + 2, 9, 0);

      // Day 1: +80 steps offline.
      sensorSource.emitReading(
        StepSensorReading(
          sensorKind: StepSensorKind.stepCounter,
          rawValue: 100,
          timestamp: day1,
          elapsedRealtimeMs: 1000,
        ),
      );
      sensorSource.emitReading(
        StepSensorReading(
          sensorKind: StepSensorKind.stepCounter,
          rawValue: 180,
          timestamp: day1.add(const Duration(seconds: 10)),
          elapsedRealtimeMs: 11000,
        ),
      );
      await queuedController.waitForPendingReadings();
      expect(queuedController.snapshot.todaySteps, 80);

      // Day 2: +120 steps offline across midnight.
      fakeNow = day2;
      sensorSource.emitReading(
        StepSensorReading(
          sensorKind: StepSensorKind.stepCounter,
          rawValue: 200,
          timestamp: day2,
          elapsedRealtimeMs: 86400000,
        ),
      );
      sensorSource.emitReading(
        StepSensorReading(
          sensorKind: StepSensorKind.stepCounter,
          rawValue: 320,
          timestamp: day2.add(const Duration(seconds: 10)),
          elapsedRealtimeMs: 86410000,
        ),
      );
      await queuedController.waitForPendingReadings();
      expect(queuedController.snapshot.isRolloverBlocked, isFalse);
      expect(queuedController.snapshot.isListening, isTrue);
      expect(queuedController.snapshot.todaySteps, 120);

      // Day 3: +50 steps offline.
      fakeNow = day3;
      sensorSource.emitReading(
        StepSensorReading(
          sensorKind: StepSensorKind.stepCounter,
          rawValue: 400,
          timestamp: day3,
          elapsedRealtimeMs: 172800000,
        ),
      );
      sensorSource.emitReading(
        StepSensorReading(
          sensorKind: StepSensorKind.stepCounter,
          rawValue: 450,
          timestamp: day3.add(const Duration(seconds: 10)),
          elapsedRealtimeMs: 172810000,
        ),
      );
      await queuedController.waitForPendingReadings();

      expect(queuedController.snapshot.isRolloverBlocked, isFalse);
      expect(queuedController.snapshot.isListening, isTrue);
      expect(queuedController.snapshot.todaySteps, 50);
      expect(queuedSyncCoordinator.pendingBatchCount, 3);
      expect(
        queuedSyncCoordinator.pendingBatches
            .map(
              (b) => '${formatStepsDate(b.calendarDate)}:${b.targetStepCount}',
            )
            .toList(),
        [
          '${formatStepsDate(day1)}:80',
          '${formatStepsDate(day2)}:120',
          '${formatStepsDate(day3)}:50',
        ],
      );
    });

    test('queue persistence failure preserves rollover safety block and sets hasPendingPriorDayBlock true', () async {
      final yesterday = DateTime(fakeNow.year, fakeNow.month, fakeNow.day - 1);
      await prefsStore.setEnabled(ownerUserId: _ownerA, enabled: true);
      await checkpointStore.save(
        DailyStepCheckpoint(
          ownerUserId: _ownerA,
          calendarDate: yesterday,
          accumulatedSteps: 900,
          sensorKind: StepSensorKind.stepCounter,
          lastCounterValue: 2900,
          lastElapsedRealtimeMs: 50000,
          lastEventTimestamp: DateTime.utc(
            yesterday.year,
            yesterday.month,
            yesterday.day,
            23,
            50,
          ),
          updatedAt: DateTime.utc(
            yesterday.year,
            yesterday.month,
            yesterday.day,
            23,
            50,
          ),
          pendingSync: true,
        ),
      );

      queueKv.failWrite = true;
      stepsRepo.saveFailure = DailyStepsFailureKind.unavailable;

      await queuedController.syncWithAuthSession(
        status: AuthSessionStatus.authenticated,
        userId: _ownerA,
        generation: 1,
      );

      expect(queuedController.snapshot.isRolloverBlocked, isTrue);
      expect(
        queuedController.snapshot.pendingPriorDayDate,
        stepsCalendarDate(yesterday),
      );
      expect(queuedController.snapshot.pendingPriorDaySteps, 900);
      expect(queuedController.snapshot.isListening, isFalse);
      expect(sensorSource.bootRestoreSyncCalls, isNotEmpty);
      expect(
        sensorSource.bootRestoreSyncCalls.last.hasPendingPriorDayBlock,
        isTrue,
      );
    });

    test('manual save and delete reconcile queued historical days without altering todaySteps', () async {
      final day1 = DateTime(fakeNow.year, fakeNow.month, fakeNow.day - 2);
      final day2 = DateTime(fakeNow.year, fakeNow.month, fakeNow.day - 1);

      await prefsStore.setEnabled(ownerUserId: _ownerA, enabled: true);
      await queueStore.enqueueOrCoalesce(
        batch: PendingStepSyncBatch(
          batchId: PendingStepSyncBatch.buildBatchId(
            ownerUserId: _ownerA,
            calendarDate: day1,
          ),
          ownerUserId: _ownerA,
          calendarDate: day1,
          targetStepCount: 1100,
          firstQueuedAt: fakeNow,
          lastUpdatedAt: fakeNow,
        ),
      );
      await queueStore.enqueueOrCoalesce(
        batch: PendingStepSyncBatch(
          batchId: PendingStepSyncBatch.buildBatchId(
            ownerUserId: _ownerA,
            calendarDate: day2,
          ),
          ownerUserId: _ownerA,
          calendarDate: day2,
          targetStepCount: 2200,
          firstQueuedAt: fakeNow,
          lastUpdatedAt: fakeNow,
        ),
      );
      stepsRepo.saveFailure = DailyStepsFailureKind.unavailable;

      await queuedController.syncWithAuthSession(
        status: AuthSessionStatus.authenticated,
        userId: _ownerA,
        generation: 1,
      );
      sensorSource.emitReading(
        StepSensorReading(
          sensorKind: StepSensorKind.stepCounter,
          rawValue: 1000,
          timestamp: fakeNow,
          elapsedRealtimeMs: 1000,
        ),
      );
      sensorSource.emitReading(
        StepSensorReading(
          sensorKind: StepSensorKind.stepCounter,
          rawValue: 1040,
          timestamp: fakeNow.add(const Duration(seconds: 5)),
          elapsedRealtimeMs: 6000,
        ),
      );
      await queuedController.waitForPendingReadings();
      expect(queuedController.snapshot.todaySteps, 40);
      expect(queuedSyncCoordinator.pendingBatchCount, 3);

      final manualDay1 = stepsRepo.seed(
        owner: _ownerA,
        date: day1,
        steps: 5000,
        source: StepRecordingSource.manual,
      );
      await queuedController.notifyManualSaveSucceeded(manualDay1);
      expect(queuedSyncCoordinator.hasPendingBatchForDate(day1), isFalse);
      expect(queuedController.snapshot.todaySteps, 40);

      await queuedController.notifyManualDeleteSucceeded(
        ownerUserId: _ownerA,
        calendarDate: day2,
      );
      expect(queuedSyncCoordinator.hasPendingBatchForDate(day2), isFalse);
      expect(queuedController.snapshot.todaySteps, 40);
      expect(queuedSyncCoordinator.pendingBatchCount, 1);
    });

    test('sign-out and account switch preserve Owner A durable queue while isolating Owner B', () async {
      final yesterday = DateTime(fakeNow.year, fakeNow.month, fakeNow.day - 1);
      await prefsStore.setEnabled(ownerUserId: _ownerA, enabled: true);
      await checkpointStore.save(
        DailyStepCheckpoint(
          ownerUserId: _ownerA,
          calendarDate: yesterday,
          accumulatedSteps: 700,
          sensorKind: StepSensorKind.stepCounter,
          lastCounterValue: 1700,
          lastElapsedRealtimeMs: 10000,
          lastEventTimestamp: DateTime.utc(
            yesterday.year,
            yesterday.month,
            yesterday.day,
            23,
            0,
          ),
          updatedAt: DateTime.utc(
            yesterday.year,
            yesterday.month,
            yesterday.day,
            23,
            0,
          ),
          pendingSync: true,
        ),
      );
      stepsRepo.saveFailure = DailyStepsFailureKind.unavailable;

      await queuedController.syncWithAuthSession(
        status: AuthSessionStatus.authenticated,
        userId: _ownerA,
        generation: 1,
      );
      expect(queuedSyncCoordinator.pendingBatchCount, 1);

      // Sign out Owner A.
      await queuedController.syncWithAuthSession(
        status: AuthSessionStatus.unauthenticated,
        userId: null,
        generation: 2,
      );
      expect(queuedSyncCoordinator.pendingBatches, isEmpty);

      // Sign in Owner B while online -> Owner A's queued batch is untouched and never synced for B.
      stepsRepo.activeOwner = _ownerB;
      stepsRepo.saveFailure = null;
      stepsRepo.savedDrafts.clear();
      await queuedController.syncWithAuthSession(
        status: AuthSessionStatus.authenticated,
        userId: _ownerB,
        generation: 3,
      );
      expect(queuedController.snapshot.hasPendingSync, isFalse);
      expect(queuedSyncCoordinator.pendingBatches, isEmpty);
      expect(stepsRepo.savedDrafts, isEmpty);

      // Owner A's durable queue is still intact on disk.
      final persistedOwnerA = (await queueStore.load(
        ownerUserId: _ownerA,
      ) as StepSyncQueueStoreSuccess<List<PendingStepSyncBatch>>).value;
      expect(persistedOwnerA.single.targetStepCount, 700);

      // Re-sign in Owner A while online after backoff elapses -> restores and syncs Owner A's queued batch.
      fakeNow = fakeNow.add(const Duration(seconds: 5));
      stepsRepo.activeOwner = _ownerA;
      await queuedController.syncWithAuthSession(
        status: AuthSessionStatus.authenticated,
        userId: _ownerA,
        generation: 4,
      );
      expect(queuedSyncCoordinator.pendingBatches, isEmpty);
      expect(queuedController.snapshot.hasPendingSync, isFalse);
      expect(stepsRepo.savedDrafts.single.stepCount, 700);
    });

    test(
      'preserves active tracking on transient unavailable auth status with retained userId and detaches when userId is null',
      () async {
        await prefsStore.setEnabled(ownerUserId: _ownerA, enabled: true);
        stepsRepo.saveFailure = DailyStepsFailureKind.unavailable;

        await queuedController.syncWithAuthSession(
          status: AuthSessionStatus.authenticated,
          userId: _ownerA,
          generation: 1,
        );
        sensorSource.emitReading(
          StepSensorReading(
            sensorKind: StepSensorKind.stepCounter,
            rawValue: 1000,
            timestamp: fakeNow,
            elapsedRealtimeMs: 1000,
          ),
        );
        sensorSource.emitReading(
          StepSensorReading(
            sensorKind: StepSensorKind.stepCounter,
            rawValue: 1250,
            timestamp: fakeNow.add(const Duration(seconds: 5)),
            elapsedRealtimeMs: 6000,
          ),
        );
        await queuedController.waitForPendingReadings();
        expect(queuedController.snapshot.todaySteps, 250);

        // Transient stream error preserves userId -> tracking stays attached and steps stay visible.
        await queuedController.syncWithAuthSession(
          status: AuthSessionStatus.unavailable,
          userId: _ownerA,
          generation: 1,
        );
        expect(queuedController.snapshot.ownerUserId, _ownerA);
        expect(queuedController.snapshot.todaySteps, 250);

        // Cold-start unavailable with null userId detaches cleanly.
        await queuedController.syncWithAuthSession(
          status: AuthSessionStatus.unavailable,
          userId: null,
          generation: 1,
        );
        expect(queuedController.snapshot.ownerUserId, isNull);
        expect(queuedController.snapshot.todaySteps, isNull);
      },
    );
  });
}
