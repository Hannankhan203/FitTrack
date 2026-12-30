import 'dart:async';

import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/profile/domain/fitness_profile.dart';
import 'package:fittrack/features/profile/domain/personal_profile.dart';
import 'package:fittrack/features/profile/domain/profile_data_repositories.dart';
import 'package:fittrack/features/profile/domain/profile_data_result.dart';
import 'package:fittrack/features/profile/domain/profile_repository.dart';
import 'package:fittrack/features/profile/domain/profile_values.dart';
import 'package:fittrack/features/steps/data/automatic_step_sync_coordinator.dart';
import 'package:fittrack/features/steps/data/local_step_checkpoint_store.dart';
import 'package:fittrack/features/steps/data/local_step_tracking_preferences_store.dart';
import 'package:fittrack/features/steps/domain/daily_step_checkpoint.dart';
import 'package:fittrack/features/steps/domain/daily_step_record.dart';
import 'package:fittrack/features/steps/domain/step_notification_service.dart';
import 'package:fittrack/features/steps/domain/step_sensor_source.dart';
import 'package:fittrack/features/steps/domain/step_tracking_models.dart';
import 'package:fittrack/features/steps/presentation/automatic_step_tracker_controller.dart';
import 'package:fittrack/features/steps/presentation/step_notification_content.dart';
import 'package:fittrack/features/steps/presentation/step_notification_coordinator.dart';
import 'package:fittrack/features/weight/domain/weight_goal.dart';
import 'package:fittrack/features/weight/domain/weight_record.dart';
import 'package:fittrack/features/weight/domain/weight_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../fakes/fake_profile_repositories.dart';
import '../support/fake_daily_steps_repository.dart';

const _ownerA = '11111111-1111-4111-8111-111111111111';
const _ownerB = '22222222-2222-4222-8222-222222222222';
const _recordId1 = '123e4567-e89b-42d3-a456-426614174901';
const _recordId2 = '123e4567-e89b-42d3-a456-426614174902';

AutomaticStepTrackingSnapshot _snapshot({
  String? ownerUserId = _ownerA,
  DateTime? activeDate,
  bool initialized = true,
  bool isEnabled = true,
  bool isListening = true,
  bool isBackgroundTrackingActive = true,
  StepPermissionState permissionState = StepPermissionState.granted,
  StepTrackingStatus status = StepTrackingStatus.listening,
  StepSensorKind activeSensor = StepSensorKind.stepCounter,
  int? todaySteps = 5420,
  DateTime? pendingPriorDayDate,
  int? pendingPriorDaySteps,
}) => AutomaticStepTrackingSnapshot(
  ownerUserId: ownerUserId,
  activeDate: activeDate ?? DateTime.utc(2026, 12, 29),
  initialized: initialized,
  isEnabled: isEnabled,
  isListening: isListening,
  isForeground: true,
  isBackgroundTrackingActive: isBackgroundTrackingActive,
  permissionState: permissionState,
  status: status,
  activeSensor: activeSensor,
  todaySteps: todaySteps,
  pendingPriorDayDate: pendingPriorDayDate,
  pendingPriorDaySteps: pendingPriorDaySteps,
);

DailyStepCheckpoint _checkpoint({
  String ownerUserId = _ownerA,
  DateTime? calendarDate,
  int accumulatedSteps = 5420,
  StepSensorKind sensorKind = StepSensorKind.stepCounter,
  int? lastCounterValue = 10000,
  int? lastElapsedRealtimeMs = 120000,
  DateTime? lastEventTimestamp,
  bool pendingSync = false,
  bool isManualBaseline = false,
}) => DailyStepCheckpoint(
  ownerUserId: ownerUserId,
  calendarDate: calendarDate ?? DateTime.utc(2026, 12, 29),
  accumulatedSteps: accumulatedSteps,
  sensorKind: sensorKind,
  lastCounterValue: lastCounterValue,
  lastEventTimestamp: lastEventTimestamp ?? DateTime.utc(2026, 12, 29, 10),
  lastElapsedRealtimeMs: lastElapsedRealtimeMs,
  updatedAt: DateTime.utc(2026, 12, 29, 10),
  pendingSync: pendingSync,
  isManualBaseline: isManualBaseline,
);

PersonalProfile _personalProfile({
  required String owner,
  double? heightCm = 175,
  MeasurementSystem unit = MeasurementSystem.metric,
}) => PersonalProfile(
  userId: owner,
  fullName: owner == _ownerA ? 'Alex Morgan' : 'Jamie Lee',
  preferredMeasurementUnit: unit,
  heightCm: heightCm,
);

FitnessProfile _fitnessProfile({
  required String owner,
  double? currentWeightKg = 80,
}) => FitnessProfile(
  userId: owner,
  preferredWeightUnit: WeightUnit.kg,
  currentWeightKg: currentWeightKg,
);

WeightRecord _weightRecord(
  double kg, {
  String owner = _ownerA,
  String id = '123e4567-e89b-42d3-a456-426614174999',
}) => WeightRecord(
  id: id,
  ownerUserId: owner,
  weightKg: kg,
  measuredOn: DateTime.utc(2026, 12, 29),
  createdAt: DateTime.utc(2026, 12, 29, 8),
  updatedAt: DateTime.utc(2026, 12, 29, 8),
);

class _FakeWeightRecordRepository implements WeightRecordRepository {
  _FakeWeightRecordRepository({WeightResult<WeightRecord?>? latestResult})
    : latestResult = latestResult ?? const WeightSuccess<WeightRecord?>(null);

  WeightResult<WeightRecord?> latestResult;

  @override
  Future<WeightResult<WeightRecord?>> getLatest() async => latestResult;

  @override
  Future<WeightResult<WeightRecord>> create(WeightRecordDraft draft) =>
      throw UnimplementedError();

  @override
  Future<WeightResult<void>> delete(
    String id, {
    required DateTime expectedUpdatedAt,
  }) => throw UnimplementedError();

  @override
  Future<WeightResult<WeightRecord?>> get(String id) =>
      throw UnimplementedError();

  @override
  Future<WeightResult<List<WeightRecord>>> listHistory({
    DateTime? from,
    DateTime? through,
    DateTime? beforeDate,
    String? beforeId,
    int limit = 30,
  }) => throw UnimplementedError();

  @override
  Future<WeightResult<WeightRecord>> update(
    String id,
    WeightRecordDraft draft, {
    required DateTime expectedUpdatedAt,
  }) => throw UnimplementedError();
}

class _FakeWeightGoalRepository implements WeightGoalRepository {
  @override
  Future<WeightResult<WeightGoal>> create(WeightGoalDraft draft) =>
      throw UnimplementedError();

  @override
  Future<WeightResult<WeightGoal?>> getCurrent() async =>
      const WeightSuccess<WeightGoal?>(null);

  @override
  Future<WeightResult<WeightGoal>> update(
    String id,
    WeightGoalDraft draft, {
    required DateTime expectedUpdatedAt,
  }) => throw UnimplementedError();
}

class _DelayedProfileRepository implements ProfileRepository {
  _DelayedProfileRepository(this.ownerUserId);

  String? ownerUserId;
  Completer<ProfileDataResult<PersonalProfile?>>? nextLoadCompleter;
  ProfileDataResult<PersonalProfile?> result =
      const ProfileDataSuccess<PersonalProfile?>(null);

  @override
  String? get currentUserId => ownerUserId;

  @override
  Future<ProfileDataResult<PersonalProfile?>> loadCurrentProfile() async {
    final pending = nextLoadCompleter;
    if (pending != null) {
      nextLoadCompleter = null;
      return pending.future;
    }
    return result;
  }

  @override
  Future<ProfileDataResult<PersonalProfile>> saveProfile(
    PersonalProfile profile,
  ) async => ProfileDataSuccess<PersonalProfile>(profile);
}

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

class _FakeNotificationService implements StepNotificationService {
  final List<StepNotificationPayload> shownPayloads =
      <StepNotificationPayload>[];
  int cancelCalls = 0;

  @override
  Future<StepNotificationPermissionResult> checkPermission() async =>
      const StepNotificationPermissionResult(
        state: StepNotificationPermissionState.granted,
        notificationsEnabled: true,
        runtimePermissionGranted: true,
        canShowNotification: true,
      );

  @override
  Future<StepNotificationPermissionResult> requestPermission() =>
      checkPermission();

  @override
  Future<StepNotificationUpdateResult> showOrUpdate(
    StepNotificationPayload payload,
  ) async {
    shownPayloads.add(payload);
    return const StepNotificationUpdateResult(
      shown: true,
      deduplicated: false,
      notificationsEnabled: true,
      permissionState: StepNotificationPermissionState.granted,
    );
  }

  @override
  Future<bool> cancel() async {
    cancelCalls++;
    return true;
  }
}

class _ProjectionFakeSensorSource
    implements
        VerifiedSpoolAckStepSensorSource,
        DisplayProjectionStepSensorSource {
  _ProjectionFakeSensorSource({
    this.nativeSessionEpoch = 1,
    this.omitEpochOnStart = false,
  });

  int nativeSessionEpoch;
  bool omitEpochOnStart;

  final StreamController<StepSensorReading> _stream =
      StreamController<StepSensorReading>.broadcast();

  final List<String> callLog = <String>[];
  final List<({String ownerUserId, String title, String body})>
  backgroundNotificationUpdates =
      <({String ownerUserId, String title, String body})>[];
  final List<DisplayProjectionSeedPayload> seededProjections =
      <DisplayProjectionSeedPayload>[];
  final List<DisplayProjectionSeedResult> queuedSeedResults =
      <DisplayProjectionSeedResult>[];
  bool throwOnNextSeed = false;

  BackgroundTrackingState backgroundState =
      const BackgroundTrackingState.inactive();
  BufferedReadingsDrainResult? pendingDrainResult;
  int drainCalls = 0;
  int ackCalls = 0;
  int getStateCalls = 0;

  @override
  Future<StepSensorCapabilities> getCapabilities() async =>
      StepSensorCapabilities(
        isSupported: true,
        hasStepCounter: true,
        hasStepDetector: false,
        preferredSensor: StepSensorKind.stepCounter,
      );

  @override
  Future<StepPermissionState> checkPermission() async =>
      StepPermissionState.granted;

  @override
  Future<StepPermissionState> requestPermission() async =>
      StepPermissionState.granted;

  @override
  Future<bool> openAppSettings() async => true;

  @override
  Future<StepSensorStartResult> startListening() async => StepSensorStartResult(
    started: true,
    status: StepTrackingStatus.listening,
    activeSensor: StepSensorKind.stepCounter,
    permissionState: StepPermissionState.granted,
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
  }) async {
    callLog.add('startBackgroundTracking');
    final normalizedOwner = ownerUserId.trim().toLowerCase();
    backgroundState = BackgroundTrackingState(
      isServiceRunning: true,
      isTrackingEnabled: trackingEnabled,
      isListening: true,
      activeOwnerUserId: normalizedOwner,
      sensorOwnership: StepSensorOwnership.backgroundService,
      activeSensor: StepSensorKind.stepCounter,
      hasBufferedReadings: pendingDrainResult?.readings.isNotEmpty ?? false,
      bufferedReadingCount: pendingDrainResult?.readings.length ?? 0,
      lastBufferedSequence: pendingDrainResult?.lastBufferedSequence ?? 0,
      lastAcknowledgedSequence: 0,
      servicePhase: BackgroundServiceStartPhase.ready,
      isReady: true,
      sessionEpoch: nativeSessionEpoch,
    );
    return BackgroundTrackingStartResult(
      started: true,
      status: BackgroundTrackingStartStatus.started,
      sensorOwnership: StepSensorOwnership.backgroundService,
      activeSensor: StepSensorKind.stepCounter,
      permissionState: StepPermissionState.granted,
      servicePhase: BackgroundServiceStartPhase.ready,
      isReady: true,
      sessionEpoch: omitEpochOnStart ? null : nativeSessionEpoch,
    );
  }

  @override
  Future<BackgroundTrackingStopResult> stopBackgroundTracking({
    String? ownerUserId,
    bool forceStop = false,
  }) async {
    backgroundState = const BackgroundTrackingState.inactive();
    return const BackgroundTrackingStopResult(
      stopped: true,
      status: BackgroundTrackingStopStatus.stopped,
      sensorOwnership: StepSensorOwnership.stopped,
    );
  }

  @override
  Future<BackgroundTrackingStopResult> clearBackgroundOwnerState({
    String? ownerUserId,
    bool forceStop = false,
  }) async {
    backgroundState = const BackgroundTrackingState.inactive();
    return const BackgroundTrackingStopResult(
      stopped: true,
      status: BackgroundTrackingStopStatus.stopped,
      sensorOwnership: StepSensorOwnership.stopped,
    );
  }

  @override
  Future<BackgroundTrackingState> getBackgroundTrackingState() async {
    getStateCalls++;
    callLog.add('getBackgroundTrackingState');
    return backgroundState;
  }

  @override
  Future<BufferedReadingsDrainResult> drainBufferedReadings({
    required String ownerUserId,
  }) async {
    drainCalls++;
    callLog.add('drainBufferedReadings');
    final queued = pendingDrainResult;
    if (queued != null &&
        queued.ownerUserId?.toLowerCase() == ownerUserId.trim().toLowerCase()) {
      return queued;
    }
    return BufferedReadingsDrainResult.empty(ownerUserId: ownerUserId);
  }

  @override
  Future<BufferedReadingsAckResult> acknowledgeBufferedReadings({
    required String ownerUserId,
    required int upToSequence,
  }) => acknowledgeBufferedReadingsVerified(
    ownerUserId: ownerUserId,
    upToSequence: upToSequence,
  );

  @override
  Future<BufferedReadingsAckResult> acknowledgeBufferedReadingsVerified({
    required String ownerUserId,
    required int upToSequence,
    String? expectedLastReadingId,
  }) async {
    ackCalls++;
    callLog.add('acknowledgeBufferedReadings');
    pendingDrainResult = null;
    backgroundState = BackgroundTrackingState(
      isServiceRunning: backgroundState.isServiceRunning,
      isTrackingEnabled: backgroundState.isTrackingEnabled,
      isListening: backgroundState.isListening,
      activeOwnerUserId: backgroundState.activeOwnerUserId,
      sensorOwnership: backgroundState.sensorOwnership,
      activeSensor: backgroundState.activeSensor,
      hasBufferedReadings: false,
      bufferedReadingCount: 0,
      lastBufferedSequence: upToSequence,
      lastAcknowledgedSequence: upToSequence,
      servicePhase: backgroundState.servicePhase,
      isReady: backgroundState.isReady,
      sessionEpoch: backgroundState.sessionEpoch,
    );
    return BufferedReadingsAckResult(
      acknowledged: true,
      status: BufferedReadingsAckStatus.ok,
      acknowledgedCount: 1,
      lastAcknowledgedSequence: upToSequence,
    );
  }

  @override
  Future<BackgroundNotificationUpdateResult> updateBackgroundNotification({
    required String ownerUserId,
    required String title,
    required String body,
  }) async {
    callLog.add('updateBackgroundNotification');
    backgroundNotificationUpdates.add((
      ownerUserId: ownerUserId,
      title: title,
      body: body,
    ));
    return const BackgroundNotificationUpdateResult(
      updated: true,
      deduplicated: false,
      notificationsEnabled: true,
      status: BackgroundNotificationUpdateStatus.ok,
    );
  }

  @override
  Future<DisplayProjectionSeedResult> seedDisplayProjection(
    DisplayProjectionSeedPayload payload,
  ) async {
    callLog.add('seedDisplayProjection');
    seededProjections.add(payload);
    if (throwOnNextSeed) {
      throwOnNextSeed = false;
      throw StateError('transient native error');
    }
    if (queuedSeedResults.isNotEmpty) {
      return queuedSeedResults.removeAt(0);
    }
    return DisplayProjectionSeedResult(
      seeded: true,
      status: DisplayProjectionSeedStatus.accepted,
      sessionEpoch: nativeSessionEpoch,
    );
  }

  @override
  Future<BootRestoreSyncResult> syncBootRestoreState({
    required String ownerUserId,
    required bool trackingEnabled,
    required bool hasPendingPriorDayBlock,
    String? lastKnownStepDate,
  }) async => const BootRestoreSyncResult(
    succeeded: true,
    status: BootRestoreSyncStatus.ok,
    eligible: true,
  );

  @override
  Future<BootRestoreSyncResult> clearBootRestoreState({
    required String ownerUserId,
  }) async => const BootRestoreSyncResult(
    succeeded: true,
    status: BootRestoreSyncStatus.cleared,
  );

  void emit(StepSensorReading reading) => _stream.add(reading);

  Future<void> close() => _stream.close();
}

void main() {
  group('buildDisplayProjectionSeedPayload', () {
    test('builds STEP_COUNTER seed with paired counter/elapsed, owner, date, and metric/imperial units', () {
      final metric = buildDisplayProjectionSeedPayload(
        snapshot: _snapshot(todaySteps: 5420),
        checkpoint: _checkpoint(
          accumulatedSteps: 5420,
          sensorKind: StepSensorKind.stepCounter,
          lastCounterValue: 10000,
          lastElapsedRealtimeMs: 120000,
        ),
        sessionEpoch: 7,
        metrics: const StepNotificationMetricsContext(
          ownerUserId: _ownerA,
          heightCm: 175,
          weightKg: 71.75,
          measurementUnit: MeasurementSystem.metric,
        ),
      );
      expect(metric, isNotNull);
      expect(metric!.ownerUserId, _ownerA);
      expect(metric.sessionEpoch, 7);
      expect(metric.activeLocalDate, '2026-12-29');
      expect(metric.baseAccumulatedSteps, 5420);
      expect(metric.sensorMode, StepSensorKind.stepCounter);
      expect(metric.baseCounterValue, 10000.0);
      expect(metric.baseElapsedRealtimeMs, 120000);
      expect(metric.heightCm, 175.0);
      expect(metric.weightKg, 71.75);
      expect(metric.measurementUnit, 'metric');

      final imperial = buildDisplayProjectionSeedPayload(
        snapshot: _snapshot(todaySteps: 5420),
        checkpoint: _checkpoint(accumulatedSteps: 5420),
        sessionEpoch: 7,
        metrics: const StepNotificationMetricsContext(
          ownerUserId: _ownerA,
          heightCm: 175,
          weightKg: 71.75,
          measurementUnit: MeasurementSystem.imperial,
        ),
      );
      expect(imperial?.measurementUnit, 'imperial');
    });

    test('builds STEP_DETECTOR seed with null counter baseline and handles missing height/weight/baseline', () {
      final detector = buildDisplayProjectionSeedPayload(
        snapshot: _snapshot(
          activeSensor: StepSensorKind.stepDetector,
          todaySteps: 320,
        ),
        checkpoint: _checkpoint(
          accumulatedSteps: 320,
          sensorKind: StepSensorKind.stepDetector,
          lastCounterValue: 500,
          lastElapsedRealtimeMs: 5000,
        ),
        sessionEpoch: 2,
        metrics: const StepNotificationMetricsContext(
          ownerUserId: _ownerA,
          heightCm: null,
          weightKg: null,
          measurementUnit: MeasurementSystem.metric,
        ),
      );
      expect(detector, isNotNull);
      expect(detector!.sensorMode, StepSensorKind.stepDetector);
      expect(detector.baseCounterValue, isNull);
      expect(detector.baseElapsedRealtimeMs, isNull);
      expect(detector.heightCm, isNull);
      expect(detector.weightKg, isNull);

      final missingBaseline = buildDisplayProjectionSeedPayload(
        snapshot: _snapshot(
          activeSensor: StepSensorKind.stepCounter,
          todaySteps: 800,
        ),
        checkpoint: _checkpoint(
          accumulatedSteps: 800,
          sensorKind: StepSensorKind.none,
          lastCounterValue: null,
          lastElapsedRealtimeMs: null,
          isManualBaseline: true,
        ),
        sessionEpoch: 3,
      );
      expect(missingBaseline, isNotNull);
      expect(missingBaseline!.sensorMode, StepSensorKind.stepCounter);
      expect(missingBaseline.baseAccumulatedSteps, 800);
      expect(missingBaseline.baseCounterValue, isNull);
      expect(missingBaseline.baseElapsedRealtimeMs, isNull);
    });

    test('rejects stale/incomplete/unowned states and isolates cross-owner metrics and checkpoints', () {
      expect(
        buildDisplayProjectionSeedPayload(
          snapshot: _snapshot(initialized: false),
          checkpoint: _checkpoint(),
          sessionEpoch: 1,
        ),
        isNull,
      );
      expect(
        buildDisplayProjectionSeedPayload(
          snapshot: _snapshot(isEnabled: false),
          checkpoint: _checkpoint(),
          sessionEpoch: 1,
        ),
        isNull,
      );
      expect(
        buildDisplayProjectionSeedPayload(
          snapshot: _snapshot(permissionState: StepPermissionState.denied),
          checkpoint: _checkpoint(),
          sessionEpoch: 1,
        ),
        isNull,
      );
      expect(
        buildDisplayProjectionSeedPayload(
          snapshot: _snapshot(
            pendingPriorDayDate: DateTime.utc(2026, 12, 28),
            pendingPriorDaySteps: 4000,
          ),
          checkpoint: _checkpoint(),
          sessionEpoch: 1,
        ),
        isNull,
      );
      expect(
        buildDisplayProjectionSeedPayload(
          snapshot: _snapshot(ownerUserId: 'bad-id'),
          checkpoint: _checkpoint(),
          sessionEpoch: 1,
        ),
        isNull,
      );
      expect(
        buildDisplayProjectionSeedPayload(
          snapshot: _snapshot(),
          checkpoint: _checkpoint(),
          sessionEpoch: 0,
        ),
        isNull,
      );
      expect(
        buildDisplayProjectionSeedPayload(
          snapshot: _snapshot(todaySteps: null),
          checkpoint: null,
          sessionEpoch: 1,
        ),
        isNull,
      );

      // Cross-owner metrics & invalid height/weight do not leak into owner A seed.
      final isolated = buildDisplayProjectionSeedPayload(
        snapshot: _snapshot(todaySteps: 1000),
        checkpoint: _checkpoint(ownerUserId: _ownerB, accumulatedSteps: 9999),
        sessionEpoch: 1,
        metrics: const StepNotificationMetricsContext(
          ownerUserId: _ownerB,
          heightCm: 195,
          weightKg: 95,
          measurementUnit: MeasurementSystem.imperial,
        ),
      );
      expect(isolated, isNotNull);
      expect(isolated!.baseAccumulatedSteps, 1000);
      expect(isolated.baseCounterValue, isNull);
      expect(isolated.heightCm, isNull);
      expect(isolated.weightKg, isNull);
      expect(isolated.measurementUnit, 'metric');
    });
  });

  group('AutomaticStepTrackerController display projection integration', () {
    test('seeds after startup with updateBackgroundNotification strictly before seedDisplayProjection, and refreshes on manual save, height, weight, unit, delete, and resume', () async {
      final profileRepos = FakeProfileRepositories(
        existingProfile: _personalProfile(
          owner: _ownerA,
          heightCm: 175,
          unit: MeasurementSystem.metric,
        ),
        existingFitnessProfile: _fitnessProfile(
          owner: _ownerA,
          currentWeightKg: 80,
        ),
      );
      profileRepos.profile.ownerUserId = _ownerA;
      profileRepos.fitness.ownerUserId = _ownerA;

      final weightRecords = _FakeWeightRecordRepository(
        latestResult: WeightSuccess<WeightRecord?>(_weightRecord(70)),
      );
      final weightRepos = WeightRepositories(
        records: weightRecords,
        goals: _FakeWeightGoalRepository(),
        authenticatedUserId: () => _ownerA,
      );
      final metricsController = StepNotificationMetricsController(
        profileRepositories: profileRepos.bundle,
        weightRepositories: weightRepos,
      );
      final stepsRepo = FakeDailyStepsRepository();
      final sensor = _ProjectionFakeSensorSource(nativeSessionEpoch: 3);
      final prefsStore = LocalStepTrackingPreferencesStore(
        store: _MemPrefsKv(),
      );
      await prefsStore.setEnabled(ownerUserId: _ownerA, enabled: true);
      final checkpointStore = LocalStepCheckpointStore(
        store: _MemCheckpointKv(),
      );
      final notificationService = _FakeNotificationService();

      final tracker = AutomaticStepTrackerController(
        sensorSource: sensor,
        preferencesStore: prefsStore,
        syncCoordinator: AutomaticStepSyncCoordinator(
          repository: stepsRepo,
          checkpointStore: checkpointStore,
        ),
        metricsController: metricsController,
        clock: () => DateTime(2026, 12, 29, 10),
      );
      final coordinator = StepNotificationCoordinator(
        tracker: tracker,
        notificationService: notificationService,
        metricsController: metricsController,
      );

      addTearDown(metricsController.dispose);
      addTearDown(coordinator.dispose);
      addTearDown(tracker.dispose);
      addTearDown(sensor.close);

      await tracker.syncWithAuthSession(
        status: AuthSessionStatus.authenticated,
        userId: _ownerA,
        generation: 1,
      );
      await metricsController.waitForPendingLoads();

      // Manual save establishes confirmed baseline and triggers notification -> seed ordering.
      await tracker.notifyManualSaveSucceeded(
        DailyStepRecord(
          id: _recordId1,
          ownerUserId: _ownerA,
          calendarDate: DateTime.utc(2026, 12, 29),
          stepCount: 10000,
          source: StepRecordingSource.manual,
          createdAt: DateTime.utc(2026, 12, 29, 10),
          updatedAt: DateTime.utc(2026, 12, 29, 10),
        ),
      );
      await coordinator.waitForPendingUpdates();
      await tracker.waitForPendingDisplayProjectionSeeds();

      expect(sensor.seededProjections, isNotEmpty);
      final firstNotifIndex = sensor.callLog.indexOf(
        'updateBackgroundNotification',
      );
      final firstSeedIndex = sensor.callLog.indexOf('seedDisplayProjection');
      expect(firstNotifIndex, greaterThanOrEqualTo(0));
      expect(firstSeedIndex, greaterThan(firstNotifIndex));

      final initialSeed = sensor.seededProjections.last;
      expect(initialSeed.ownerUserId, _ownerA);
      expect(initialSeed.sessionEpoch, 3);
      expect(initialSeed.baseAccumulatedSteps, 10000);
      expect(initialSeed.heightCm, 175.0);
      expect(initialSeed.weightKg, 70.0);
      expect(initialSeed.measurementUnit, 'metric');
      expect(
        notificationService.shownPayloads.last.stepCount,
        tracker.snapshot.todaySteps,
      );

      // Height edit refreshes seed without changing step count.
      profileRepos.profile.existingProfile = _personalProfile(
        owner: _ownerA,
        heightCm: 182,
        unit: MeasurementSystem.metric,
      );
      await coordinator.refreshMetrics();
      await tracker.waitForPendingDisplayProjectionSeeds();
      expect(sensor.seededProjections.last.baseAccumulatedSteps, 10000);
      expect(sensor.seededProjections.last.heightCm, 182.0);

      // Weight edit refreshes seed without changing step count.
      weightRecords.latestResult = WeightSuccess<WeightRecord?>(
        _weightRecord(74.5),
      );
      await coordinator.refreshMetrics();
      await tracker.waitForPendingDisplayProjectionSeeds();
      expect(sensor.seededProjections.last.weightKg, 74.5);

      // Measurement-unit edit refreshes seed without changing step count.
      profileRepos.profile.existingProfile = _personalProfile(
        owner: _ownerA,
        heightCm: 182,
        unit: MeasurementSystem.imperial,
      );
      await coordinator.refreshMetrics();
      await tracker.waitForPendingDisplayProjectionSeeds();
      expect(sensor.seededProjections.last.measurementUnit, 'imperial');

      // Weight deletion clears weightKg on seed.
      weightRecords.latestResult = const WeightSuccess<WeightRecord?>(null);
      profileRepos.fitness.existingProfile = _fitnessProfile(
        owner: _ownerA,
        currentWeightKg: null,
      );
      await coordinator.refreshMetrics();
      await tracker.waitForPendingDisplayProjectionSeeds();
      expect(sensor.seededProjections.last.weightKg, isNull);

      // Duplicate identical resume/refresh does not spam redundant seeds after completion.
      final seedCountBeforeResume = sensor.seededProjections.length;
      final notifCountBeforeResume =
          sensor.backgroundNotificationUpdates.length;
      await tracker.setForeground(false);
      await tracker.setForeground(true);
      await tracker.waitForPendingDisplayProjectionSeeds();
      expect(
        sensor.backgroundNotificationUpdates.length,
        greaterThanOrEqualTo(notifCountBeforeResume + 1),
      );
      expect(
        sensor.seededProjections.length,
        greaterThanOrEqualTo(seedCountBeforeResume + 1),
      );
      final afterFirstResume = sensor.seededProjections.length;
      await tracker.waitForPendingDisplayProjectionSeeds();
      expect(sensor.seededProjections.length, afterFirstResume);

      // Manual delete re-anchors to 0 with null counter baseline.
      await tracker.notifyManualDeleteSucceeded(
        ownerUserId: _ownerA,
        calendarDate: DateTime.utc(2026, 12, 29),
      );
      await tracker.waitForPendingDisplayProjectionSeeds();
      expect(sensor.seededProjections.last.baseAccumulatedSteps, 0);
      expect(sensor.seededProjections.last.baseCounterValue, isNull);
      expect(sensor.seededProjections.last.baseElapsedRealtimeMs, isNull);
    });

    test('defers seeding until spool recovery finishes without double-counting buffered readings', () async {
      final checkpointStore = LocalStepCheckpointStore(
        store: _MemCheckpointKv(),
      );
      await checkpointStore.save(
        _checkpoint(
          accumulatedSteps: 1000,
          sensorKind: StepSensorKind.stepCounter,
          lastCounterValue: 5000,
          lastElapsedRealtimeMs: 10000,
          lastEventTimestamp: DateTime(2026, 12, 29, 9, 50),
        ),
      );
      final prefsStore = LocalStepTrackingPreferencesStore(
        store: _MemPrefsKv(),
      );
      await prefsStore.setEnabled(ownerUserId: _ownerA, enabled: true);

      final sensor = _ProjectionFakeSensorSource(nativeSessionEpoch: 2)
        ..pendingDrainResult = BufferedReadingsDrainResult(
          status: BufferedReadingsDrainStatus.ok,
          ownerUserId: _ownerA,
          lastBufferedSequence: 1,
          lastAcknowledgedSequence: 0,
          readings: <BufferedStepReading>[
            BufferedStepReading(
              sequence: 1,
              ownerUserId: _ownerA,
              readingId: 'reading-1',
              reading: StepSensorReading(
                sensorKind: StepSensorKind.stepCounter,
                rawValue: 5040.0,
                timestamp: DateTime(2026, 12, 29, 9, 55),
                elapsedRealtimeMs: 25000,
              ),
            ),
          ],
        );

      final tracker = AutomaticStepTrackerController(
        sensorSource: sensor,
        preferencesStore: prefsStore,
        syncCoordinator: AutomaticStepSyncCoordinator(
          repository: FakeDailyStepsRepository(),
          checkpointStore: checkpointStore,
        ),
        clock: () => DateTime(2026, 12, 29, 10),
      );
      addTearDown(tracker.dispose);
      addTearDown(sensor.close);

      await tracker.syncWithAuthSession(
        status: AuthSessionStatus.authenticated,
        userId: _ownerA,
        generation: 1,
      );
      await tracker.waitForPendingDisplayProjectionSeeds();

      // Recovery completed before the authoritative seed was dispatched.
      final drainIdx = sensor.callLog.indexOf('drainBufferedReadings');
      final ackIdx = sensor.callLog.indexOf('acknowledgeBufferedReadings');
      final seedIdx = sensor.callLog.indexOf('seedDisplayProjection');
      expect(drainIdx, greaterThanOrEqualTo(0));
      expect(ackIdx, greaterThan(drainIdx));
      expect(seedIdx, greaterThan(ackIdx));

      // No duplicate accumulation: 1000 + (5040 - 5000) == 1040.
      expect(tracker.snapshot.todaySteps, 1040);
      expect(sensor.seededProjections.last.baseAccumulatedSteps, 1040);
      expect(sensor.seededProjections.last.baseCounterValue, 5040.0);
      expect(sensor.seededProjections.last.baseElapsedRealtimeMs, 25000);
    });

    test('retries once on staleSession with fresh sessionEpoch and recovers from transient seed errors', () async {
      final prefsStore = LocalStepTrackingPreferencesStore(
        store: _MemPrefsKv(),
      );
      await prefsStore.setEnabled(ownerUserId: _ownerA, enabled: true);
      final sensor = _ProjectionFakeSensorSource(
        nativeSessionEpoch: 5,
        omitEpochOnStart: true,
      );
      final tracker = AutomaticStepTrackerController(
        sensorSource: sensor,
        preferencesStore: prefsStore,
        syncCoordinator: AutomaticStepSyncCoordinator(
          repository: FakeDailyStepsRepository(),
          checkpointStore: LocalStepCheckpointStore(store: _MemCheckpointKv()),
        ),
        clock: () => DateTime(2026, 12, 29, 10),
      );
      addTearDown(tracker.dispose);
      addTearDown(sensor.close);

      await tracker.syncWithAuthSession(
        status: AuthSessionStatus.authenticated,
        userId: _ownerA,
        generation: 1,
      );

      // 1. Transient failure must not break tracking; subsequent manual save retries.
      sensor.throwOnNextSeed = true;
      await tracker.notifyManualSaveSucceeded(
        DailyStepRecord(
          id: _recordId1,
          ownerUserId: _ownerA,
          calendarDate: DateTime.utc(2026, 12, 29),
          stepCount: 500,
          source: StepRecordingSource.manual,
          createdAt: DateTime.utc(2026, 12, 29, 10),
          updatedAt: DateTime.utc(2026, 12, 29, 10),
        ),
      );
      await tracker.waitForPendingDisplayProjectionSeeds();
      expect(tracker.snapshot.todaySteps, 500);
      expect(sensor.getStateCalls, greaterThanOrEqualTo(1));
      expect(sensor.seededProjections.last.sessionEpoch, 5);

      // 2. staleSession with newer positive epoch retries exactly once.
      final countBeforeStale = sensor.seededProjections.length;
      sensor.nativeSessionEpoch = 9;
      sensor.queuedSeedResults.add(
        const DisplayProjectionSeedResult(
          seeded: false,
          status: DisplayProjectionSeedStatus.staleSession,
          sessionEpoch: 9,
        ),
      );
      await tracker.notifyManualSaveSucceeded(
        DailyStepRecord(
          id: _recordId2,
          ownerUserId: _ownerA,
          calendarDate: DateTime.utc(2026, 12, 29),
          stepCount: 750,
          source: StepRecordingSource.manual,
          createdAt: DateTime.utc(2026, 12, 29, 10, 5),
          updatedAt: DateTime.utc(2026, 12, 29, 10, 5),
        ),
      );
      await tracker.waitForPendingDisplayProjectionSeeds();

      expect(sensor.seededProjections.length, countBeforeStale + 2);
      expect(sensor.seededProjections[countBeforeStale].sessionEpoch, 5);
      expect(sensor.seededProjections[countBeforeStale + 1].sessionEpoch, 9);
      expect(
        sensor.seededProjections[countBeforeStale + 1].baseAccumulatedSteps,
        750,
      );
    });

    test(
      'isolates owner switch and sign-out during delayed async metric loads',
      () async {
        final delayedProfileRepo = _DelayedProfileRepository(_ownerA);
        final completerA = Completer<ProfileDataResult<PersonalProfile?>>();
        delayedProfileRepo.nextLoadCompleter = completerA;

        final fakeRepos = FakeProfileRepositories(
          existingFitnessProfile: _fitnessProfile(
            owner: _ownerB,
            currentWeightKg: 58,
          ),
        );
        fakeRepos.fitness.ownerUserId = _ownerB;

        final metricsController = StepNotificationMetricsController(
          profileRepositories: ProfileDataRepositories(
            profile: delayedProfileRepo,
            fitnessProfile: fakeRepos.fitness,
            fitnessTargets: fakeRepos.targets,
          ),
          weightRepositories: WeightRepositories(
            records: _FakeWeightRecordRepository(),
            goals: _FakeWeightGoalRepository(),
            authenticatedUserId: () => _ownerB,
          ),
        );
        final prefsStore = LocalStepTrackingPreferencesStore(
          store: _MemPrefsKv(),
        );
        await prefsStore.setEnabled(ownerUserId: _ownerA, enabled: true);
        await prefsStore.setEnabled(ownerUserId: _ownerB, enabled: true);

        final sensor = _ProjectionFakeSensorSource(nativeSessionEpoch: 1);
        final tracker = AutomaticStepTrackerController(
          sensorSource: sensor,
          preferencesStore: prefsStore,
          syncCoordinator: AutomaticStepSyncCoordinator(
            repository: FakeDailyStepsRepository(),
            checkpointStore: LocalStepCheckpointStore(
              store: _MemCheckpointKv(),
            ),
          ),
          metricsController: metricsController,
          clock: () => DateTime(2026, 12, 29, 10),
        );
        addTearDown(metricsController.dispose);
        addTearDown(tracker.dispose);
        addTearDown(sensor.close);

        final loadA = metricsController.syncOwner(_ownerA);

        // Switch to owner B before owner A's delayed profile completes.
        delayedProfileRepo.ownerUserId = _ownerB;
        delayedProfileRepo.result = ProfileDataSuccess<PersonalProfile?>(
          _personalProfile(
            owner: _ownerB,
            heightCm: 162,
            unit: MeasurementSystem.imperial,
          ),
        );
        await tracker.syncWithAuthSession(
          status: AuthSessionStatus.authenticated,
          userId: _ownerB,
          generation: 2,
        );
        await metricsController.syncOwner(_ownerB, forceRefresh: true);

        completerA.complete(
          ProfileDataSuccess<PersonalProfile?>(
            _personalProfile(owner: _ownerA, heightCm: 195),
          ),
        );
        await loadA;

        await tracker.notifyManualSaveSucceeded(
          DailyStepRecord(
            id: _recordId1,
            ownerUserId: _ownerB,
            calendarDate: DateTime.utc(2026, 12, 29),
            stepCount: 2200,
            source: StepRecordingSource.manual,
            createdAt: DateTime.utc(2026, 12, 29, 10),
            updatedAt: DateTime.utc(2026, 12, 29, 10),
          ),
        );
        await tracker.waitForPendingDisplayProjectionSeeds();

        expect(sensor.seededProjections.last.ownerUserId, _ownerB);
        expect(sensor.seededProjections.last.heightCm, 162.0);
        expect(sensor.seededProjections.last.weightKg, 58.0);
        expect(sensor.seededProjections.last.measurementUnit, 'imperial');

        // Sign-out during delayed profile load drops result and never seeds.
        final signOutCompleter =
            Completer<ProfileDataResult<PersonalProfile?>>();
        delayedProfileRepo.nextLoadCompleter = signOutCompleter;
        final loadBeforeSignOut = metricsController.syncOwner(
          _ownerB,
          forceRefresh: true,
        );
        final seedsBeforeSignOut = sensor.seededProjections.length;
        await tracker.syncWithAuthSession(
          status: AuthSessionStatus.unauthenticated,
          userId: null,
          generation: 3,
        );
        signOutCompleter.complete(
          ProfileDataSuccess<PersonalProfile?>(
            _personalProfile(owner: _ownerB, heightCm: 199),
          ),
        );
        await loadBeforeSignOut;
        await tracker.waitForPendingDisplayProjectionSeeds();

        expect(metricsController.currentOwner, isNull);
        expect(sensor.seededProjections.length, seedsBeforeSignOut);
      },
    );
  });
}
