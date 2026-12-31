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
import 'package:fittrack/features/steps/domain/daily_steps_repository.dart';
import 'package:fittrack/features/steps/domain/step_goal.dart';
import 'package:fittrack/features/steps/domain/step_goal_history_entry.dart';
import 'package:fittrack/features/steps/domain/step_metrics_estimator.dart';
import 'package:fittrack/features/steps/domain/step_notification_service.dart';
import 'package:fittrack/features/steps/domain/step_sensor_source.dart';
import 'package:fittrack/features/steps/domain/step_tracking_models.dart';
import 'package:fittrack/features/steps/presentation/automatic_step_tracker_controller.dart';
import 'package:fittrack/features/steps/presentation/automatic_step_tracker_scope.dart';
import 'package:fittrack/features/steps/presentation/step_formatters.dart';
import 'package:fittrack/features/steps/presentation/step_notification_content.dart';
import 'package:fittrack/features/steps/presentation/step_notification_coordinator.dart';
import 'package:fittrack/features/steps/presentation/step_notification_coordinator_scope.dart';
import 'package:fittrack/features/weight/domain/weight_goal.dart';
import 'package:fittrack/features/weight/domain/weight_record.dart';
import 'package:fittrack/features/weight/domain/weight_repository.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../fakes/fake_profile_repositories.dart';
import '../support/fake_daily_steps_repository.dart';
import '../support/pump_until_complete.dart';

const _ownerA = '11111111-1111-4111-8111-111111111111';
const _ownerB = '22222222-2222-4222-8222-222222222222';

AutomaticStepTrackingSnapshot _snapshot({
  String? ownerUserId = _ownerA,
  int? todaySteps = 5420,
  bool isBackgroundTrackingActive = false,
  StepSensorKind activeSensor = StepSensorKind.none,
}) => AutomaticStepTrackingSnapshot(
  ownerUserId: ownerUserId,
  activeDate: DateTime.utc(2026, 12, 29),
  initialized: true,
  isEnabled: true,
  isListening: true,
  isForeground: true,
  isBackgroundTrackingActive: isBackgroundTrackingActive,
  permissionState: StepPermissionState.granted,
  status: StepTrackingStatus.listening,
  activeSensor: activeSensor,
  todaySteps: todaySteps,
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
  Completer<WeightResult<WeightRecord?>>? nextLoadCompleter;
  int getLatestCalls = 0;

  @override
  Future<WeightResult<WeightRecord?>> getLatest() async {
    getLatestCalls++;
    final pending = nextLoadCompleter;
    if (pending != null) {
      nextLoadCompleter = null;
      return pending.future;
    }
    return latestResult;
  }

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

  @override
  String? get currentUserId => ownerUserId;

  Completer<ProfileDataResult<PersonalProfile?>>? nextLoadCompleter;
  ProfileDataResult<PersonalProfile?> result =
      const ProfileDataSuccess<PersonalProfile?>(null);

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

class _FakeSensorSource
    implements
        StructuredBackgroundNotificationStepSensorSource,
        StructuredBackgroundStartStepSensorSource {
  final StreamController<StepSensorReading> _stream =
      StreamController<StepSensorReading>.broadcast();

  final List<({String ownerUserId, String title, String body})>
  backgroundNotificationUpdates =
      <({String ownerUserId, String title, String body})>[];

  final List<
    ({
      String ownerUserId,
      String title,
      String body,
      Map<String, Object?>? displaySnapshot,
    })
  >
  structuredBackgroundUpdates =
      <
        ({
          String ownerUserId,
          String title,
          String body,
          Map<String, Object?>? displaySnapshot,
        })
      >[];

  final List<Map<String, Object?>?> startedSnapshots =
      <Map<String, Object?>?>[];

  Completer<BackgroundTrackingStartResult>? nextStartCompleter;

  BackgroundTrackingState backgroundState =
      const BackgroundTrackingState.inactive();

  @override
  Future<StepSensorCapabilities> getCapabilities() async =>
      const StepSensorCapabilities(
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
  Future<StepSensorStartResult> startListening() async =>
      const StepSensorStartResult(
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
  }) => startBackgroundTrackingWithSnapshot(
    ownerUserId: ownerUserId,
    trackingEnabled: trackingEnabled,
    notificationTitle: notificationTitle,
    notificationBody: notificationBody,
  );

  @override
  Future<BackgroundTrackingStartResult> startBackgroundTrackingWithSnapshot({
    required String ownerUserId,
    required bool trackingEnabled,
    String? notificationTitle,
    String? notificationBody,
    Map<String, Object?>? displaySnapshot,
  }) async {
    startedSnapshots.add(displaySnapshot);
    final pendingStart = nextStartCompleter;
    if (pendingStart != null) {
      nextStartCompleter = null;
      return pendingStart.future;
    }
    backgroundState = BackgroundTrackingState(
      isServiceRunning: true,
      isTrackingEnabled: trackingEnabled,
      isListening: true,
      activeOwnerUserId: ownerUserId.trim().toLowerCase(),
      sensorOwnership: StepSensorOwnership.backgroundService,
      activeSensor: StepSensorKind.stepCounter,
      hasBufferedReadings: false,
      bufferedReadingCount: 0,
      lastBufferedSequence: 0,
      lastAcknowledgedSequence: 0,
      servicePhase: BackgroundServiceStartPhase.ready,
      isReady: true,
    );
    return const BackgroundTrackingStartResult(
      started: true,
      status: BackgroundTrackingStartStatus.started,
      sensorOwnership: StepSensorOwnership.backgroundService,
      activeSensor: StepSensorKind.stepCounter,
      permissionState: StepPermissionState.granted,
      servicePhase: BackgroundServiceStartPhase.ready,
      isReady: true,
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
  Future<BackgroundTrackingState> getBackgroundTrackingState() async =>
      backgroundState;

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
  Future<BootRestoreSyncResult> clearBootRestoreState({
    required String ownerUserId,
  }) async => const BootRestoreSyncResult(
    succeeded: true,
    status: BootRestoreSyncStatus.cleared,
  );

  @override
  Future<BackgroundNotificationUpdateResult> updateBackgroundNotification({
    required String ownerUserId,
    required String title,
    required String body,
  }) async {
    backgroundNotificationUpdates.add((
      ownerUserId: ownerUserId,
      title: title,
      body: body,
    ));
    structuredBackgroundUpdates.add((
      ownerUserId: ownerUserId,
      title: title,
      body: body,
      displaySnapshot: null,
    ));
    return const BackgroundNotificationUpdateResult(
      updated: true,
      deduplicated: false,
      notificationsEnabled: true,
      status: BackgroundNotificationUpdateStatus.ok,
    );
  }

  @override
  Future<BackgroundNotificationUpdateResult>
  updateBackgroundNotificationWithSnapshot({
    required String ownerUserId,
    required String title,
    required String body,
    Map<String, Object?>? displaySnapshot,
  }) async {
    backgroundNotificationUpdates.add((
      ownerUserId: ownerUserId,
      title: title,
      body: body,
    ));
    structuredBackgroundUpdates.add((
      ownerUserId: ownerUserId,
      title: title,
      body: body,
      displaySnapshot: displaySnapshot,
    ));
    return const BackgroundNotificationUpdateResult(
      updated: true,
      deduplicated: false,
      notificationsEnabled: true,
      status: BackgroundNotificationUpdateStatus.ok,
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

  void emit(StepSensorReading reading) => _stream.add(reading);

  Future<void> close() => _stream.close();
}

void main() {
  group('buildStepNotificationPayload — formatting and calculation parity', () {
    test(
      'formats three-metric notification matching Dashboard formulas and units',
      () {
        final payload = buildStepNotificationPayload(
          _snapshot(todaySteps: 5420),
          metrics: const StepNotificationMetricsContext(
            ownerUserId: _ownerA,
            heightCm: null,
            weightKg: 71.75,
            measurementUnit: MeasurementSystem.metric,
          ),
        );

        expect(payload.title, StepNotificationPayload.defaultTitle);
        expect(payload.body, '5,420 steps · Est. 3.90 km · ~140 kcal');
        expect(payload.stepCount, 5420);
      },
    );

    test('matches StepMetricsEstimator and step_formatters across height, fallback, and units', () {
      const steps = 10000;
      const heightCm = 175.0;
      const weightKg = 70.0;

      final estimate = StepMetricsEstimator.estimate(
        steps: steps,
        heightCm: heightCm,
        weightKg: weightKg,
      );
      final expectedMetricDistance = formatWalkingDistanceResult(
        estimate.distance,
        unit: MeasurementSystem.metric,
      );
      final expectedImperialDistance = formatWalkingDistanceResult(
        estimate.distance,
        unit: MeasurementSystem.imperial,
      );
      final expectedCalories = formatActiveCaloriesResult(
        estimate.activeCalories,
      );

      final metricPayload = buildStepNotificationPayload(
        _snapshot(todaySteps: steps),
        metrics: const StepNotificationMetricsContext(
          ownerUserId: _ownerA,
          heightCm: heightCm,
          weightKg: weightKg,
          measurementUnit: MeasurementSystem.metric,
        ),
      );
      final imperialPayload = buildStepNotificationPayload(
        _snapshot(todaySteps: steps),
        metrics: const StepNotificationMetricsContext(
          ownerUserId: _ownerA,
          heightCm: heightCm,
          weightKg: weightKg,
          measurementUnit: MeasurementSystem.imperial,
        ),
      );

      expect(
        metricPayload.body,
        '10,000 steps · Est. $expectedMetricDistance · ~$expectedCalories',
      );
      expect(metricPayload.body, '10,000 steps · Est. 7.25 km · ~254 kcal');
      expect(
        imperialPayload.body,
        '10,000 steps · Est. $expectedImperialDistance · ~$expectedCalories',
      );
      expect(imperialPayload.body, '10,000 steps · Est. 4.50 mi · ~254 kcal');

      // 1-decimal rule >= 10 km using profile height vs average-stride fallback.
      final largeWithHeight = buildStepNotificationPayload(
        _snapshot(todaySteps: 15000),
        metrics: const StepNotificationMetricsContext(
          ownerUserId: _ownerA,
          heightCm: 180,
          weightKg: 80,
          measurementUnit: MeasurementSystem.metric,
        ),
      );
      final largeFallback = buildStepNotificationPayload(
        _snapshot(todaySteps: 15000),
        metrics: const StepNotificationMetricsContext(
          ownerUserId: _ownerA,
          heightCm: null,
          weightKg: 80,
          measurementUnit: MeasurementSystem.metric,
        ),
      );
      expect(largeWithHeight.body, '15,000 steps · Est. 11.2 km · ~447 kcal');
      expect(largeFallback.body, '15,000 steps · Est. 10.8 km · ~432 kcal');
    });

    test('formats zero steps distinctly and preserves fallback for null or negative steps', () {
      final zeroPayload = buildStepNotificationPayload(
        _snapshot(todaySteps: 0),
        metrics: const StepNotificationMetricsContext(
          ownerUserId: _ownerA,
          heightCm: 170,
          weightKg: null,
          measurementUnit: MeasurementSystem.metric,
        ),
      );
      final nullPayload = buildStepNotificationPayload(
        _snapshot(todaySteps: null),
        metrics: const StepNotificationMetricsContext(
          ownerUserId: _ownerA,
          heightCm: 170,
          weightKg: 70,
        ),
      );
      final negativePayload = buildStepNotificationPayload(
        _snapshot(todaySteps: -5),
        metrics: const StepNotificationMetricsContext(
          ownerUserId: _ownerA,
          heightCm: 170,
          weightKg: 70,
        ),
      );

      expect(zeroPayload.body, '0 steps · Est. 0 km · ~0 kcal');
      expect(zeroPayload.stepCount, 0);

      expect(nullPayload.body, StepNotificationPayload.fallbackBody);
      expect(nullPayload.stepCount, isNull);

      expect(negativePayload.body, StepNotificationPayload.fallbackBody);
      expect(negativePayload.stepCount, isNull);
    });

    test('omits active calorie segment when weight is missing or invalid', () {
      final missingWeight = buildStepNotificationPayload(
        _snapshot(todaySteps: 5420),
        metrics: const StepNotificationMetricsContext(
          ownerUserId: _ownerA,
          heightCm: null,
          weightKg: null,
        ),
      );
      final invalidZeroWeight = buildStepNotificationPayload(
        _snapshot(todaySteps: 5420),
        metrics: const StepNotificationMetricsContext(
          ownerUserId: _ownerA,
          heightCm: null,
          weightKg: 0,
        ),
      );
      final invalidHugeWeight = buildStepNotificationPayload(
        _snapshot(todaySteps: 5420),
        metrics: const StepNotificationMetricsContext(
          ownerUserId: _ownerA,
          heightCm: null,
          weightKg: 1200,
        ),
      );

      expect(missingWeight.body, '5,420 steps · Est. 3.90 km');
      expect(invalidZeroWeight.body, '5,420 steps · Est. 3.90 km');
      expect(invalidHugeWeight.body, '5,420 steps · Est. 3.90 km');
    });

    test('ignores metrics belonging to a different owner', () {
      final payload = buildStepNotificationPayload(
        _snapshot(ownerUserId: _ownerA, todaySteps: 5420),
        metrics: const StepNotificationMetricsContext(
          ownerUserId: _ownerB,
          heightCm: 190,
          weightKg: 95,
          measurementUnit: MeasurementSystem.imperial,
        ),
      );

      expect(payload.body, '5,420 steps · Est. 3.90 km');
    });
  });

  group('StepNotificationMetricsController — precedence and isolation', () {
    test('prefers latest valid weight record and falls back to fitness profile when missing', () async {
      final profileRepos = FakeProfileRepositories(
        existingProfile: _personalProfile(
          owner: _ownerA,
          heightCm: 175,
          unit: MeasurementSystem.imperial,
        ),
        existingFitnessProfile: _fitnessProfile(
          owner: _ownerA,
          currentWeightKg: 85,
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

      final controller = StepNotificationMetricsController(
        profileRepositories: profileRepos.bundle,
        weightRepositories: weightRepos,
      );
      addTearDown(controller.dispose);

      await controller.syncOwner(_ownerA);
      expect(controller.metrics.ownerUserId, _ownerA);
      expect(controller.metrics.heightCm, 175);
      expect(controller.metrics.weightKg, 70);
      expect(controller.metrics.measurementUnit, MeasurementSystem.imperial);

      // Removing saved weight falls back to fitness profile weight.
      weightRecords.latestResult = const WeightSuccess<WeightRecord?>(null);
      await controller.refreshForOwner(_ownerA);
      expect(controller.metrics.weightKg, 85);

      // Clearing fitness profile weight yields null without fabrication.
      profileRepos.fitness.existingProfile = _fitnessProfile(
        owner: _ownerA,
        currentWeightKg: null,
      );
      await controller.refreshForOwner(_ownerA);
      expect(controller.metrics.weightKg, isNull);
    });

    test('blocks fitness-profile fallback weight on unauthenticated or ownershipMismatch failures', () async {
      final profileRepos = FakeProfileRepositories(
        existingProfile: _personalProfile(owner: _ownerA, heightCm: 170),
        existingFitnessProfile: _fitnessProfile(
          owner: _ownerA,
          currentWeightKg: 80,
        ),
      );
      profileRepos.profile.ownerUserId = _ownerA;
      profileRepos.fitness.ownerUserId = _ownerA;

      final weightRecords = _FakeWeightRecordRepository(
        latestResult: const WeightFailure<WeightRecord?>(
          WeightFailureKind.unauthenticated,
        ),
      );
      final weightRepos = WeightRepositories(
        records: weightRecords,
        goals: _FakeWeightGoalRepository(),
        authenticatedUserId: () => _ownerA,
      );

      final controller = StepNotificationMetricsController(
        profileRepositories: profileRepos.bundle,
        weightRepositories: weightRepos,
      );
      addTearDown(controller.dispose);

      await controller.syncOwner(_ownerA);
      expect(controller.metrics.weightKg, isNull);

      weightRecords.latestResult = const WeightFailure<WeightRecord?>(
        WeightFailureKind.ownershipMismatch,
      );
      await controller.refreshForOwner(_ownerA);
      expect(controller.metrics.weightKg, isNull);
    });

    test('discards stale async owner results and clears cached metrics synchronously on sign-out and switch', () async {
      final delayedProfileRepo = _DelayedProfileRepository(_ownerA);
      final completerA = Completer<ProfileDataResult<PersonalProfile?>>();
      delayedProfileRepo.nextLoadCompleter = completerA;

      final profileBundle = ProfileDataRepositories(
        profile: delayedProfileRepo,
        fitnessProfile: FakeFitnessProfileRepository(
          _fitnessProfile(owner: _ownerA, currentWeightKg: 88),
        )..ownerUserId = _ownerA,
        fitnessTargets: FakeFitnessTargetsRepository(null)
          ..ownerUserId = _ownerA,
      );
      final weightRecords = _FakeWeightRecordRepository(
        latestResult: WeightSuccess<WeightRecord?>(_weightRecord(74)),
      );
      var currentAuthOwner = _ownerA;
      final weightRepos = WeightRepositories(
        records: weightRecords,
        goals: _FakeWeightGoalRepository(),
        authenticatedUserId: () => currentAuthOwner,
      );

      final controller = StepNotificationMetricsController(
        profileRepositories: profileBundle,
        weightRepositories: weightRepos,
      );
      addTearDown(controller.dispose);

      // Start slow load for owner A.
      final loadA = controller.syncOwner(_ownerA);
      await Future<void>.delayed(Duration.zero);

      // Switch to owner B before owner A completes.
      currentAuthOwner = _ownerB;
      delayedProfileRepo.ownerUserId = _ownerB;
      delayedProfileRepo.result = ProfileDataSuccess<PersonalProfile?>(
        _personalProfile(
          owner: _ownerB,
          heightCm: 162,
          unit: MeasurementSystem.imperial,
        ),
      );
      weightRecords.latestResult = WeightSuccess<WeightRecord?>(
        _weightRecord(58, owner: _ownerB),
      );

      final loadB = controller.syncOwner(_ownerB);

      // Metrics for A are immediately cleared when switching to B.
      expect(controller.metrics.heightCm, isNull);
      expect(controller.metrics.weightKg, isNull);
      expect(controller.metricsForOwner(_ownerA).weightKg, isNull);

      // Complete owner A's delayed profile load with stale A metrics.
      completerA.complete(
        ProfileDataSuccess<PersonalProfile?>(
          _personalProfile(owner: _ownerA, heightCm: 190),
        ),
      );
      await Future.wait(<Future<void>>[loadA, loadB]);

      expect(controller.currentOwner, _ownerB);
      expect(controller.metrics.ownerUserId, _ownerB);
      expect(controller.metrics.heightCm, 162);
      expect(controller.metrics.weightKg, 58);
      expect(controller.metrics.measurementUnit, MeasurementSystem.imperial);

      // Sign-out clears cached metrics synchronously.
      controller.clear();
      expect(controller.currentOwner, isNull);
      expect(controller.metrics, const StepNotificationMetricsContext.empty());
      expect(
        controller.metricsForOwner(_ownerB),
        const StepNotificationMetricsContext.empty(),
      );
    });
  });

  group(
    'Foreground & background notification synchronization with metrics',
    () {
      test('produces identical foreground and background payloads and updates without step changes on height, weight, unit edits, and sign-out', () async {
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
        String? activeAuthOwner = _ownerA;
        final weightRepos = WeightRepositories(
          records: weightRecords,
          goals: _FakeWeightGoalRepository(),
          authenticatedUserId: () => activeAuthOwner,
        );

        final metricsController = StepNotificationMetricsController(
          profileRepositories: profileRepos.bundle,
          weightRepositories: weightRepos,
        );
        final stepsRepo = FakeDailyStepsRepository();
        final sensor = _FakeSensorSource();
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
        await tracker.notifyManualSaveSucceeded(
          DailyStepRecord(
            id: '123e4567-e89b-42d3-a456-426614174901',
            ownerUserId: _ownerA,
            calendarDate: DateTime.utc(2026, 12, 29),
            stepCount: 10000,
            source: StepRecordingSource.manual,
            createdAt: DateTime.utc(2026, 12, 29, 10),
            updatedAt: DateTime.utc(2026, 12, 29, 10),
          ),
        );
        await coordinator.waitForPendingUpdates();
        await tracker.waitForPendingBackgroundNotifications();

        const initialExpectedBody = '10,000 steps · Est. 7.25 km · ~254 kcal';
        expect(
          notificationService.shownPayloads.last.body,
          initialExpectedBody,
        );
        expect(
          sensor.backgroundNotificationUpdates.last.body,
          initialExpectedBody,
        );

        // 1. Weight change updates both foreground & background without changing steps.
        weightRecords.latestResult = WeightSuccess<WeightRecord?>(
          _weightRecord(80),
        );
        await coordinator.refreshMetrics();
        await coordinator.waitForPendingUpdates();
        await tracker.waitForPendingBackgroundNotifications();

        const weightUpdatedBody = '10,000 steps · Est. 7.25 km · ~290 kcal';
        expect(notificationService.shownPayloads.last.body, weightUpdatedBody);
        expect(
          sensor.backgroundNotificationUpdates.last.body,
          weightUpdatedBody,
        );

        // 2. Height change updates both foreground & background without changing steps.
        profileRepos.profile.existingProfile = _personalProfile(
          owner: _ownerA,
          heightCm: 180,
          unit: MeasurementSystem.metric,
        );
        await coordinator.refreshMetrics();
        await coordinator.waitForPendingUpdates();
        await tracker.waitForPendingBackgroundNotifications();

        const heightUpdatedBody = '10,000 steps · Est. 7.45 km · ~298 kcal';
        expect(notificationService.shownPayloads.last.body, heightUpdatedBody);
        expect(
          sensor.backgroundNotificationUpdates.last.body,
          heightUpdatedBody,
        );

        // 3. Measurement preference change (metric -> imperial) updates both without changing steps.
        profileRepos.profile.existingProfile = _personalProfile(
          owner: _ownerA,
          heightCm: 180,
          unit: MeasurementSystem.imperial,
        );
        await coordinator.refreshMetrics();
        await coordinator.waitForPendingUpdates();
        await tracker.waitForPendingBackgroundNotifications();

        const unitUpdatedBody = '10,000 steps · Est. 4.63 mi · ~298 kcal';
        expect(notificationService.shownPayloads.last.body, unitUpdatedBody);
        expect(sensor.backgroundNotificationUpdates.last.body, unitUpdatedBody);

        // 4. Deleting weight record and fitness weight omits calories cleanly.
        weightRecords.latestResult = const WeightSuccess<WeightRecord?>(null);
        profileRepos.fitness.existingProfile = _fitnessProfile(
          owner: _ownerA,
          currentWeightKg: null,
        );
        await coordinator.refreshMetrics();
        await coordinator.waitForPendingUpdates();
        await tracker.waitForPendingBackgroundNotifications();

        const noCaloriesBody = '10,000 steps · Est. 4.63 mi';
        expect(notificationService.shownPayloads.last.body, noCaloriesBody);
        expect(sensor.backgroundNotificationUpdates.last.body, noCaloriesBody);

        // 5. Sign out clears cached metrics and cancels notification; owner B cannot see owner A metrics.
        activeAuthOwner = null;
        await tracker.syncWithAuthSession(
          status: AuthSessionStatus.unauthenticated,
          userId: null,
          generation: 2,
        );
        await coordinator.waitForPendingUpdates();
        expect(metricsController.currentOwner, isNull);
        expect(
          metricsController.metrics,
          const StepNotificationMetricsContext.empty(),
        );
        expect(notificationService.cancelCalls, greaterThanOrEqualTo(1));

        activeAuthOwner = _ownerB;
        profileRepos.profile.ownerUserId = _ownerB;
        profileRepos.fitness.ownerUserId = _ownerB;
        profileRepos.profile.existingProfile = _personalProfile(
          owner: _ownerB,
          heightCm: 165,
          unit: MeasurementSystem.metric,
        );
        profileRepos.fitness.existingProfile = _fitnessProfile(
          owner: _ownerB,
          currentWeightKg: 60,
        );
        await prefsStore.setEnabled(ownerUserId: _ownerB, enabled: true);

        await tracker.syncWithAuthSession(
          status: AuthSessionStatus.authenticated,
          userId: _ownerB,
          generation: 3,
        );
        await metricsController.waitForPendingLoads();
        await tracker.notifyManualSaveSucceeded(
          DailyStepRecord(
            id: '123e4567-e89b-42d3-a456-426614174902',
            ownerUserId: _ownerB,
            calendarDate: DateTime.utc(2026, 12, 29),
            stepCount: 5000,
            source: StepRecordingSource.manual,
            createdAt: DateTime.utc(2026, 12, 29, 10),
            updatedAt: DateTime.utc(2026, 12, 29, 10),
          ),
        );
        await coordinator.waitForPendingUpdates();
        await tracker.waitForPendingBackgroundNotifications();

        // 5000 * (165 * 0.00414) / 1000 = 3.4155 km -> 3.42 km; 60 * 3.4155 * 0.50 = 102.465 -> 102 kcal.
        expect(
          notificationService.shownPayloads.last.body,
          '5,000 steps · Est. 3.42 km · ~102 kcal',
        );
        expect(
          sensor.backgroundNotificationUpdates.last.body,
          '5,000 steps · Est. 3.42 km · ~102 kcal',
        );
      });

      test('live sensor increments and app resume refresh multi-metric foreground and background notifications', () async {
        final profileRepos = FakeProfileRepositories(
          existingProfile: _personalProfile(
            owner: _ownerA,
            heightCm: 175,
            unit: MeasurementSystem.metric,
          ),
          existingFitnessProfile: _fitnessProfile(
            owner: _ownerA,
            currentWeightKg: 70,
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
        final sensor = _FakeSensorSource();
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

        // Anchor hardware counter at 1,000 then advance by 5,420 steps.
        sensor.emit(
          StepSensorReading(
            sensorKind: StepSensorKind.stepCounter,
            rawValue: 1000,
            timestamp: DateTime(2026, 12, 29, 10, 1),
            elapsedRealtimeMs: 10000,
          ),
        );
        sensor.emit(
          StepSensorReading(
            sensorKind: StepSensorKind.stepCounter,
            rawValue: 6420,
            timestamp: DateTime(2026, 12, 29, 10, 2),
            elapsedRealtimeMs: 70000,
          ),
        );
        await tracker.waitForPendingReadings();
        await coordinator.waitForPendingUpdates();
        await tracker.waitForPendingBackgroundNotifications();

        // 5420 * (175 * 0.00414) / 1000 = 3.92679 km -> 3.93 km; 70 * 3.92679 * 0.50 = 137.43765 -> 137 kcal.
        const walkedBody = '5,420 steps · Est. 3.93 km · ~137 kcal';
        expect(notificationService.shownPayloads.last.body, walkedBody);
        expect(sensor.backgroundNotificationUpdates.last.body, walkedBody);

        // Simulate out-of-band profile/weight edit followed by app resume.
        weightRecords.latestResult = WeightSuccess<WeightRecord?>(
          _weightRecord(80),
        );
        await tracker.handleAppLifecycleState(AppLifecycleState.resumed);
        await metricsController.waitForPendingLoads();
        await coordinator.waitForPendingUpdates();
        await tracker.waitForPendingBackgroundNotifications();

        // 80 * 3.92679 * 0.50 = 157.0716 -> 157 kcal.
        const resumedBody = '5,420 steps · Est. 3.93 km · ~157 kcal';
        expect(notificationService.shownPayloads.last.body, resumedBody);
        expect(sensor.backgroundNotificationUpdates.last.body, resumedBody);
      });

      testWidgets(
        'StepNotificationCoordinatorScope.refreshMetricsIfPresent refreshes via scope and no-ops when unscoped',
        (tester) async {
          late BuildContext unscopedContext;
          await tester.pumpWidget(
            Directionality(
              textDirection: TextDirection.ltr,
              child: Builder(
                builder: (context) {
                  unscopedContext = context;
                  return const SizedBox.shrink();
                },
              ),
            ),
          );
          // Isolated widget trees without scopes must not throw.
          StepNotificationCoordinatorScope.refreshMetricsIfPresent(
            unscopedContext,
          );

          final profileRepos = FakeProfileRepositories(
            existingProfile: _personalProfile(
              owner: _ownerA,
              heightCm: 175,
              unit: MeasurementSystem.metric,
            ),
            existingFitnessProfile: _fitnessProfile(
              owner: _ownerA,
              currentWeightKg: 70,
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
          final sensor = _FakeSensorSource();
          final prefsStore = LocalStepTrackingPreferencesStore(
            store: _MemPrefsKv(),
          );
          await pumpUntilComplete(
            tester,
            prefsStore.setEnabled(ownerUserId: _ownerA, enabled: true),
          );
          final notificationService = _FakeNotificationService();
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
          final coordinator = StepNotificationCoordinator(
            tracker: tracker,
            notificationService: notificationService,
            metricsController: metricsController,
          );

          addTearDown(metricsController.dispose);
          addTearDown(coordinator.dispose);
          addTearDown(tracker.dispose);
          addTearDown(sensor.close);

          await pumpUntilComplete(
            tester,
            tracker.syncWithAuthSession(
              status: AuthSessionStatus.authenticated,
              userId: _ownerA,
              generation: 1,
            ),
          );
          await pumpUntilComplete(
            tester,
            metricsController.waitForPendingLoads(),
          );
          await pumpUntilComplete(
            tester,
            tracker.notifyManualSaveSucceeded(
              DailyStepRecord(
                id: '123e4567-e89b-42d3-a456-426614174903',
                ownerUserId: _ownerA,
                calendarDate: DateTime.utc(2026, 12, 29),
                stepCount: 10000,
                source: StepRecordingSource.manual,
                createdAt: DateTime.utc(2026, 12, 29, 10),
                updatedAt: DateTime.utc(2026, 12, 29, 10),
              ),
            ),
          );
          await pumpUntilComplete(tester, coordinator.waitForPendingUpdates());

          late BuildContext scopedContext;
          await tester.pumpWidget(
            Directionality(
              textDirection: TextDirection.ltr,
              child: AutomaticStepTrackerScope(
                controller: tracker,
                child: StepNotificationCoordinatorScope(
                  coordinator: coordinator,
                  child: Builder(
                    builder: (context) {
                      scopedContext = context;
                      return const SizedBox.shrink();
                    },
                  ),
                ),
              ),
            ),
          );

          weightRecords.latestResult = WeightSuccess<WeightRecord?>(
            _weightRecord(80),
          );
          StepNotificationCoordinatorScope.refreshMetricsIfPresent(
            scopedContext,
          );
          await tester.pump();
          await pumpUntilComplete(
            tester,
            metricsController.waitForPendingLoads(),
          );
          await pumpUntilComplete(tester, coordinator.waitForPendingUpdates());
          await pumpUntilComplete(
            tester,
            tracker.waitForPendingBackgroundNotifications(),
          );

          expect(
            notificationService.shownPayloads.last.body,
            '10,000 steps · Est. 7.25 km · ~290 kcal',
          );
          expect(
            sensor.backgroundNotificationUpdates.last.body,
            '10,000 steps · Est. 7.25 km · ~290 kcal',
          );
        },
      );
    },
  );

  group('StepNotificationDisplaySnapshot and dynamic goal parity', () {
    test('populates structured snapshot for configured goal, goal reached, and no-goal state', () {
      final partial = buildStepNotificationPayload(
        _snapshot(todaySteps: 5420),
        metrics: const StepNotificationMetricsContext(
          ownerUserId: _ownerA,
          heightCm: null,
          weightKg: 71.75,
          measurementUnit: MeasurementSystem.metric,
          dailyGoal: 10000,
        ),
      );
      final pSnap = partial.displaySnapshot!;
      expect(pSnap.stepCount, 5420);
      expect(pSnap.distanceText, '3.90 km');
      expect(pSnap.caloriesText, '140 kcal');
      expect(pSnap.measurementUnit, 'metric');
      expect(pSnap.dailyGoal, 10000);
      expect(pSnap.progressPercent, 54);
      expect(pSnap.remainingSteps, 4580);
      expect(pSnap.goalReached, isFalse);
      expect(pSnap.noGoalState, isFalse);

      final reached = buildStepNotificationPayload(
        _snapshot(todaySteps: 12500),
        metrics: const StepNotificationMetricsContext(
          ownerUserId: _ownerA,
          heightCm: 175,
          weightKg: 70,
          measurementUnit: MeasurementSystem.imperial,
          dailyGoal: 10000,
        ),
      );
      final rSnap = reached.displaySnapshot!;
      expect(rSnap.progressPercent, 100);
      expect(rSnap.remainingSteps, 0);
      expect(rSnap.goalReached, isTrue);
      expect(rSnap.noGoalState, isFalse);
      expect(rSnap.measurementUnit, 'imperial');

      final noGoal = buildStepNotificationPayload(
        _snapshot(todaySteps: 0),
        metrics: const StepNotificationMetricsContext(
          ownerUserId: _ownerA,
          heightCm: 170,
          weightKg: null,
          measurementUnit: MeasurementSystem.metric,
          dailyGoal: null,
        ),
      );
      final nSnap = noGoal.displaySnapshot!;
      expect(nSnap.noGoalState, isTrue);
      expect(nSnap.dailyGoal, isNull);
      expect(nSnap.progressPercent, isNull);
      expect(nSnap.remainingSteps, isNull);
      expect(nSnap.goalReached, isFalse);
      // Missing weight must never fabricate 0 kcal in the structured snapshot.
      expect(nSnap.caloriesText, isNull);
    });

    test('DisplayProjectionSeedPayload forwards valid dailyGoal and omits invalid values', () {
      final seed = buildDisplayProjectionSeedPayload(
        snapshot: _snapshot(
          todaySteps: 3200,
          activeSensor: StepSensorKind.stepCounter,
        ),
        checkpoint: null,
        sessionEpoch: 2,
        metrics: const StepNotificationMetricsContext(
          ownerUserId: _ownerA,
          heightCm: 175,
          weightKg: 70,
          measurementUnit: MeasurementSystem.metric,
          dailyGoal: 8000,
        ),
      );
      expect(seed, isNotNull);
      expect(seed!.dailyGoal, 8000);
      expect(seed.toChannelMap()['dailyGoal'], 8000);

      for (final invalidGoal in <int?>[null, 0, -5, 100001]) {
        final noGoalSeed = buildDisplayProjectionSeedPayload(
          snapshot: _snapshot(
            todaySteps: 3200,
            activeSensor: StepSensorKind.stepCounter,
          ),
          checkpoint: null,
          sessionEpoch: 2,
          metrics: StepNotificationMetricsContext(
            ownerUserId: _ownerA,
            dailyGoal: invalidGoal,
          ),
        );
        expect(noGoalSeed, isNotNull);
        expect(noGoalSeed!.dailyGoal, isNull);
        expect(noGoalSeed.toChannelMap().containsKey('dailyGoal'), isFalse);
      }
    });

    test('resolves effective dynamic goal from history/fallback, syncs goal-only edits to foreground and background, and preserves goal on offline failure', () async {
      final profileRepos = FakeProfileRepositories(
        existingProfile: _personalProfile(
          owner: fakeStepsOwner,
          heightCm: 175,
          unit: MeasurementSystem.metric,
        ),
        existingFitnessProfile: _fitnessProfile(
          owner: fakeStepsOwner,
          currentWeightKg: 70,
        ),
      );
      profileRepos.profile.ownerUserId = fakeStepsOwner;
      profileRepos.fitness.ownerUserId = fakeStepsOwner;

      final weightRecords = _FakeWeightRecordRepository(
        latestResult: WeightSuccess<WeightRecord?>(
          _weightRecord(70, owner: fakeStepsOwner),
        ),
      );
      final weightRepos = WeightRepositories(
        records: weightRecords,
        goals: _FakeWeightGoalRepository(),
        authenticatedUserId: () => fakeStepsOwner,
      );

      final stepsRepo = FakeDailyStepsRepository();
      // Fallback getGoal() present, but effective-dated history takes precedence.
      stepsRepo.goal = StepGoal(
        userId: fakeStepsOwner,
        dailyTarget: 6500,
        createdAt: DateTime.utc(2026, 12, 1),
        updatedAt: DateTime.utc(2026, 12, 1),
      );
      await stepsRepo.saveGoalHistory(
        StepGoalHistoryDraft(
          effectiveDate: DateTime.utc(2026, 12, 10),
          dailyTarget: 9000,
        ),
      );
      // Future goal entry must not override today's active goal.
      await stepsRepo.saveGoalHistory(
        StepGoalHistoryDraft(
          effectiveDate: DateTime.utc(2099, 1, 1),
          dailyTarget: 15000,
        ),
      );

      final metricsController = StepNotificationMetricsController(
        profileRepositories: profileRepos.bundle,
        weightRepositories: weightRepos,
        dailyStepsRepository: stepsRepo,
      );
      final sensor = _FakeSensorSource();
      final prefsStore = LocalStepTrackingPreferencesStore(
        store: _MemPrefsKv(),
      );
      await prefsStore.setEnabled(ownerUserId: fakeStepsOwner, enabled: true);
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
        userId: fakeStepsOwner,
        generation: 1,
      );
      await metricsController.waitForPendingLoads();
      await tracker.notifyManualSaveSucceeded(
        DailyStepRecord(
          id: '123e4567-e89b-42d3-a456-426614174905',
          ownerUserId: fakeStepsOwner,
          calendarDate: DateTime.utc(2026, 12, 29),
          stepCount: 4500,
          source: StepRecordingSource.manual,
          createdAt: DateTime.utc(2026, 12, 29, 10),
          updatedAt: DateTime.utc(2026, 12, 29, 10),
        ),
      );
      await coordinator.waitForPendingUpdates();
      await tracker.waitForPendingBackgroundNotifications();

      expect(metricsController.metrics.dailyGoal, 9000);
      expect(
        notificationService.shownPayloads.last.displaySnapshot?.dailyGoal,
        9000,
      );
      expect(
        notificationService.shownPayloads.last.displaySnapshot?.progressPercent,
        50,
      );
      expect(
        sensor.structuredBackgroundUpdates.last.displaySnapshot?['dailyGoal'],
        9000,
      );

      // Update today's goal without any change to step count.
      await stepsRepo.saveGoalHistory(
        StepGoalHistoryDraft(
          effectiveDate: DateTime.utc(2026, 12, 20),
          dailyTarget: 10000,
        ),
      );
      await coordinator.refreshMetrics();
      await coordinator.waitForPendingUpdates();
      await tracker.waitForPendingBackgroundNotifications();

      expect(metricsController.metrics.dailyGoal, 10000);
      expect(
        notificationService.shownPayloads.last.displaySnapshot?.dailyGoal,
        10000,
      );
      expect(
        notificationService.shownPayloads.last.displaySnapshot?.progressPercent,
        45,
      );
      expect(
        sensor.structuredBackgroundUpdates.last.displaySnapshot?['dailyGoal'],
        10000,
      );
      expect(
        sensor
            .structuredBackgroundUpdates
            .last
            .displaySnapshot?['progressPercent'],
        45,
      );

      // Transient offline read failures retain previously loaded goal for same owner.
      stepsRepo.goalHistoryReadFailure = DailyStepsFailureKind.unavailable;
      stepsRepo.goalReadFailure = DailyStepsFailureKind.unavailable;
      await coordinator.refreshMetrics();
      expect(metricsController.metrics.dailyGoal, 10000);

      // Owner switch clears prior goal immediately and rejects other owner's data.
      await metricsController.syncOwner(_ownerB);
      expect(metricsController.metrics.dailyGoal, isNull);
    });

    test('forwards displaySnapshot on startBackgroundTracking and resyncs if goal changes before ready confirmation', () async {
      final profileRepos = FakeProfileRepositories(
        existingProfile: _personalProfile(
          owner: fakeStepsOwner,
          heightCm: 175,
          unit: MeasurementSystem.metric,
        ),
        existingFitnessProfile: _fitnessProfile(
          owner: fakeStepsOwner,
          currentWeightKg: 70,
        ),
      );
      profileRepos.profile.ownerUserId = fakeStepsOwner;
      profileRepos.fitness.ownerUserId = fakeStepsOwner;

      final weightRecords = _FakeWeightRecordRepository(
        latestResult: WeightSuccess<WeightRecord?>(
          _weightRecord(70, owner: fakeStepsOwner),
        ),
      );
      final weightRepos = WeightRepositories(
        records: weightRecords,
        goals: _FakeWeightGoalRepository(),
        authenticatedUserId: () => fakeStepsOwner,
      );

      final stepsRepo = FakeDailyStepsRepository();
      await stepsRepo.saveGoalHistory(
        StepGoalHistoryDraft(
          effectiveDate: DateTime.utc(2026, 12, 10),
          dailyTarget: 8000,
        ),
      );

      final metricsController = StepNotificationMetricsController(
        profileRepositories: profileRepos.bundle,
        weightRepositories: weightRepos,
        dailyStepsRepository: stepsRepo,
      );
      final sensor = _FakeSensorSource();
      final prefsStore = LocalStepTrackingPreferencesStore(
        store: _MemPrefsKv(),
      );
      await prefsStore.setEnabled(ownerUserId: fakeStepsOwner, enabled: true);
      final checkpointStore = LocalStepCheckpointStore(
        store: _MemCheckpointKv(),
      );
      await checkpointStore.save(
        DailyStepCheckpoint(
          ownerUserId: fakeStepsOwner,
          calendarDate: DateTime.utc(2026, 12, 29),
          accumulatedSteps: 4000,
          sensorKind: StepSensorKind.stepCounter,
          updatedAt: DateTime.utc(2026, 12, 29, 9),
          pendingSync: true,
        ),
      );

      final startCompleter = Completer<BackgroundTrackingStartResult>();
      sensor.nextStartCompleter = startCompleter;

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

      addTearDown(metricsController.dispose);
      addTearDown(tracker.dispose);
      addTearDown(sensor.close);

      await metricsController.syncOwner(fakeStepsOwner);

      final syncFuture = tracker.syncWithAuthSession(
        status: AuthSessionStatus.authenticated,
        userId: fakeStepsOwner,
        generation: 1,
      );

      // Wait until startBackgroundTrackingWithSnapshot has dispatched with the initial 8,000 goal.
      for (var i = 0; i < 20 && sensor.startedSnapshots.isEmpty; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(sensor.startedSnapshots, isNotEmpty);
      expect(sensor.startedSnapshots.last?['dailyGoal'], 8000);
      expect(sensor.startedSnapshots.last?['progressPercent'], 50);

      // Update goal while startBackgroundTracking is still waiting for native readiness.
      await stepsRepo.saveGoalHistory(
        StepGoalHistoryDraft(
          effectiveDate: DateTime.utc(2026, 12, 29),
          dailyTarget: 10000,
        ),
      );
      await metricsController.refreshForOwner(fakeStepsOwner, force: true);

      sensor.backgroundState = const BackgroundTrackingState(
        isServiceRunning: true,
        isTrackingEnabled: true,
        isListening: true,
        activeOwnerUserId: fakeStepsOwner,
        sensorOwnership: StepSensorOwnership.backgroundService,
        activeSensor: StepSensorKind.stepCounter,
        hasBufferedReadings: false,
        bufferedReadingCount: 0,
        lastBufferedSequence: 0,
        lastAcknowledgedSequence: 0,
        servicePhase: BackgroundServiceStartPhase.ready,
        isReady: true,
      );
      startCompleter.complete(
        const BackgroundTrackingStartResult(
          started: true,
          status: BackgroundTrackingStartStatus.started,
          sensorOwnership: StepSensorOwnership.backgroundService,
          activeSensor: StepSensorKind.stepCounter,
          permissionState: StepPermissionState.granted,
          servicePhase: BackgroundServiceStartPhase.ready,
          isReady: true,
        ),
      );

      await syncFuture;
      await tracker.waitForPendingBackgroundNotifications();

      // Readiness must detect that displaySnapshot.dailyGoal changed (8000 -> 10000)
      // even though step count, title, and body remained unchanged.
      expect(sensor.structuredBackgroundUpdates, isNotEmpty);
      expect(
        sensor.structuredBackgroundUpdates.last.displaySnapshot?['dailyGoal'],
        10000,
      );
      expect(
        sensor
            .structuredBackgroundUpdates
            .last
            .displaySnapshot?['progressPercent'],
        40,
      );
    });

    test(
      'StepNotificationMetricsController preserves height, weight, unit, and goal across transient failures and clears on authoritative empty or owner switch',
      () async {
        final profileRepo = _DelayedProfileRepository(_ownerA)
          ..result = ProfileDataSuccess(
            _personalProfile(
              owner: _ownerA,
              heightCm: 175,
              unit: MeasurementSystem.imperial,
            ),
          );
        final fitnessRepos = FakeProfileRepositories(
          existingFitnessProfile: _fitnessProfile(
            owner: _ownerA,
            currentWeightKg: 80,
          ),
        )..fitness.ownerUserId = _ownerA;
        final weightRepo = _FakeWeightRecordRepository(
          latestResult: WeightSuccess(_weightRecord(72, owner: _ownerA)),
        );
        final stepsRepo = FakeDailyStepsRepository()
          ..goal = StepGoal(
            userId: _ownerA,
            dailyTarget: 9000,
            createdAt: DateTime.utc(2026, 1, 1),
            updatedAt: DateTime.utc(2026, 1, 1),
          );

        final controller = StepNotificationMetricsController(
          profileRepositories: ProfileDataRepositories(
            profile: profileRepo,
            fitnessProfile: fitnessRepos.fitness,
            fitnessTargets: fitnessRepos.targets,
          ),
          weightRepositories: WeightRepositories(
            records: weightRepo,
            goals: _FakeWeightGoalRepository(),
            authenticatedUserId: () => profileRepo.ownerUserId,
          ),
          dailyStepsRepository: stepsRepo,
        );
        addTearDown(controller.dispose);

        await controller.syncOwner(_ownerA);
        expect(controller.metrics.ownerUserId, _ownerA);
        expect(controller.metrics.heightCm, 175);
        expect(controller.metrics.measurementUnit, MeasurementSystem.imperial);
        expect(controller.metrics.weightKg, 72);
        expect(controller.metrics.dailyGoal, 9000);

        // Transient failures across all 4 reads preserve every prior metric.
        profileRepo.result = const ProfileDataFailure(
          ProfileFailureKind.unavailable,
        );
        fitnessRepos.fitness.loadOverride = const ProfileDataFailure(
          ProfileFailureKind.unexpected,
        );
        weightRepo.latestResult = const WeightFailure(
          WeightFailureKind.unavailable,
        );
        stepsRepo
          ..goalReadFailure = DailyStepsFailureKind.unavailable
          ..goalHistoryReadFailure = DailyStepsFailureKind.unavailable;
        await controller.refreshForOwner(_ownerA, force: true);

        expect(controller.metrics.heightCm, 175);
        expect(controller.metrics.measurementUnit, MeasurementSystem.imperial);
        expect(controller.metrics.weightKg, 72);
        expect(controller.metrics.dailyGoal, 9000);

        // Authoritative success replaces preserved metrics.
        profileRepo.result = ProfileDataSuccess(
          _personalProfile(
            owner: _ownerA,
            heightCm: 180,
            unit: MeasurementSystem.metric,
          ),
        );
        fitnessRepos.fitness.loadOverride = null;
        weightRepo.latestResult = WeightSuccess(
          _weightRecord(75, owner: _ownerA),
        );
        stepsRepo
          ..goalReadFailure = null
          ..goalHistoryReadFailure = null
          ..goal = StepGoal(
            userId: _ownerA,
            dailyTarget: 10000,
            createdAt: DateTime.utc(2026, 1, 1),
            updatedAt: DateTime.utc(2026, 1, 2),
          );
        await controller.refreshForOwner(_ownerA, force: true);

        expect(controller.metrics.heightCm, 180);
        expect(controller.metrics.measurementUnit, MeasurementSystem.metric);
        expect(controller.metrics.weightKg, 75);
        expect(controller.metrics.dailyGoal, 10000);

        // Authoritative empty responses clear metrics to null / metric default.
        profileRepo.result = const ProfileDataSuccess(null);
        fitnessRepos.fitness.existingProfile = null;
        weightRepo.latestResult = const WeightSuccess(null);
        stepsRepo.goal = null;
        await controller.refreshForOwner(_ownerA, force: true);

        expect(controller.metrics.heightCm, isNull);
        expect(controller.metrics.measurementUnit, MeasurementSystem.metric);
        expect(controller.metrics.weightKg, isNull);
        expect(controller.metrics.dailyGoal, isNull);

        // Re-populate Owner A, then switch to Owner B offline -> zero leakage.
        profileRepo.result = ProfileDataSuccess(
          _personalProfile(
            owner: _ownerA,
            heightCm: 175,
            unit: MeasurementSystem.imperial,
          ),
        );
        weightRepo.latestResult = WeightSuccess(
          _weightRecord(72, owner: _ownerA),
        );
        stepsRepo.goal = StepGoal(
          userId: _ownerA,
          dailyTarget: 9000,
          createdAt: DateTime.utc(2026, 1, 1),
          updatedAt: DateTime.utc(2026, 1, 3),
        );
        await controller.refreshForOwner(_ownerA, force: true);
        expect(controller.metrics.weightKg, 72);

        profileRepo
          ..ownerUserId = _ownerB
          ..result = const ProfileDataFailure(ProfileFailureKind.unavailable);
        fitnessRepos.fitness
          ..ownerUserId = _ownerB
          ..loadOverride = const ProfileDataFailure(
            ProfileFailureKind.unavailable,
          );
        weightRepo.latestResult = const WeightFailure(
          WeightFailureKind.unavailable,
        );
        stepsRepo
          ..goalReadFailure = DailyStepsFailureKind.unavailable
          ..goalHistoryReadFailure = DailyStepsFailureKind.unavailable;
        await controller.syncOwner(_ownerB);

        expect(controller.metrics.ownerUserId, _ownerB);
        expect(controller.metrics.heightCm, isNull);
        expect(controller.metrics.measurementUnit, MeasurementSystem.metric);
        expect(controller.metrics.weightKg, isNull);
        expect(controller.metrics.dailyGoal, isNull);

        // Explicit sign-out clears metrics completely.
        await controller.syncOwner(null);
        expect(controller.metrics, const StepNotificationMetricsContext.empty());
      },
    );
  });
}
