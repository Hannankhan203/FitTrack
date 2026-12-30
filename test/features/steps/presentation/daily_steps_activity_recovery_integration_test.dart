import 'dart:async';

import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/steps/data/automatic_step_sync_coordinator.dart';
import 'package:fittrack/features/steps/data/daily_steps_gateway.dart';
import 'package:fittrack/features/steps/data/local_daily_step_activity_store.dart';
import 'package:fittrack/features/steps/data/local_step_checkpoint_store.dart';
import 'package:fittrack/features/steps/data/local_step_sync_queue_store.dart';
import 'package:fittrack/features/steps/data/local_step_tracking_preferences_store.dart';
import 'package:fittrack/features/steps/data/supabase_daily_steps_repository.dart';
import 'package:fittrack/features/steps/domain/daily_step_activity.dart';
import 'package:fittrack/features/steps/domain/daily_steps_repository.dart';
import 'package:fittrack/features/steps/domain/step_goal_history_entry.dart';
import 'package:fittrack/features/steps/domain/step_sensor_source.dart';
import 'package:fittrack/features/steps/domain/step_tracking_models.dart';
import 'package:fittrack/features/steps/presentation/automatic_step_tracker_controller.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_daily_steps_gateway.dart';
import '../support/fake_daily_steps_repository.dart';

const _ownerA = fakeStepsOwner;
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

class _MemQueueKv implements StepSyncQueueKeyValueStore {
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

class _MemActivityKv implements StepActivityKeyValueStore {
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

class _FakeSensorSource implements StepSensorSource {
  final StreamController<StepSensorReading> _stream =
      StreamController<StepSensorReading>.broadcast();
  final Map<String, List<BufferedStepReading>> _spools =
      <String, List<BufferedStepReading>>{};

  void emitReading(StepSensorReading reading) => _stream.add(reading);

  void addBuffered(String ownerUserId, BufferedStepReading entry) {
    final owner = ownerUserId.trim().toLowerCase();
    _spools.putIfAbsent(owner, () => <BufferedStepReading>[]).add(entry);
  }

  @override
  Future<StepSensorCapabilities> getCapabilities() async =>
      const StepSensorCapabilities(
        isSupported: true,
        hasStepCounter: true,
        hasStepDetector: true,
        preferredSensor: StepSensorKind.stepDetector,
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
        activeSensor: StepSensorKind.stepDetector,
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
  }) async => const BackgroundTrackingStartResult(
    started: true,
    status: BackgroundTrackingStartStatus.started,
    sensorOwnership: StepSensorOwnership.backgroundService,
    activeSensor: StepSensorKind.stepDetector,
    permissionState: StepPermissionState.granted,
  );

  @override
  Future<BackgroundTrackingStopResult> stopBackgroundTracking({
    String? ownerUserId,
    bool forceStop = false,
  }) async => const BackgroundTrackingStopResult.notActive();

  @override
  Future<BackgroundTrackingStopResult> clearBackgroundOwnerState({
    String? ownerUserId,
    bool forceStop = false,
  }) async => const BackgroundTrackingStopResult.notActive();

  @override
  Future<BackgroundTrackingState> getBackgroundTrackingState() async {
    final ownerEntry = _spools.entries
        .where((entry) => entry.value.isNotEmpty)
        .firstOrNull;
    if (ownerEntry == null) {
      return const BackgroundTrackingState.inactive();
    }
    final list = ownerEntry.value;
    return BackgroundTrackingState(
      isServiceRunning: false,
      isTrackingEnabled: true,
      isListening: false,
      activeOwnerUserId: ownerEntry.key,
      sensorOwnership: StepSensorOwnership.stopped,
      activeSensor: StepSensorKind.stepDetector,
      hasBufferedReadings: true,
      bufferedReadingCount: list.length,
      lastBufferedSequence: list.last.sequence,
      lastAcknowledgedSequence: 0,
    );
  }

  @override
  Future<BufferedReadingsDrainResult> drainBufferedReadings({
    required String ownerUserId,
  }) async {
    final owner = ownerUserId.trim().toLowerCase();
    final entries = List<BufferedStepReading>.unmodifiable(
      _spools[owner] ?? const <BufferedStepReading>[],
    );
    return BufferedReadingsDrainResult(
      status: BufferedReadingsDrainStatus.ok,
      ownerUserId: owner,
      readings: entries,
      lastBufferedSequence: entries.isEmpty ? 0 : entries.last.sequence,
      lastAcknowledgedSequence: 0,
    );
  }

  @override
  Future<BufferedReadingsAckResult> acknowledgeBufferedReadings({
    required String ownerUserId,
    required int upToSequence,
  }) async {
    final owner = ownerUserId.trim().toLowerCase();
    final list = _spools[owner];
    var removed = 0;
    if (list != null) {
      final before = list.length;
      list.removeWhere((e) => e.sequence <= upToSequence);
      removed = before - list.length;
    }
    return BufferedReadingsAckResult(
      acknowledged: true,
      status: BufferedReadingsAckStatus.ok,
      acknowledgedCount: removed,
      lastAcknowledgedSequence: upToSequence,
    );
  }

  @override
  Future<BackgroundNotificationUpdateResult> updateBackgroundNotification({
    required String ownerUserId,
    required String title,
    required String body,
  }) async => const BackgroundNotificationUpdateResult(
    updated: true,
    deduplicated: false,
    notificationsEnabled: true,
    status: BackgroundNotificationUpdateStatus.ok,
  );

  @override
  Future<BootRestoreSyncResult> syncBootRestoreState({
    required String ownerUserId,
    required bool trackingEnabled,
    required bool hasPendingPriorDayBlock,
    String? lastKnownStepDate,
  }) async => BootRestoreSyncResult(
    succeeded: true,
    status: BootRestoreSyncStatus.ok,
    eligible: trackingEnabled && !hasPendingPriorDayBlock,
  );

  @override
  Future<BootRestoreSyncResult> clearBootRestoreState({
    required String ownerUserId,
  }) async => const BootRestoreSyncResult(
    succeeded: true,
    status: BootRestoreSyncStatus.cleared,
    eligible: false,
  );

  Future<void> close() => _stream.close();
}

void main() {
  test('recovers compacted buffered readings into hourly activity without double-counting and isolates owners', () async {
    final now = DateTime(2026, 12, 28, 10, 30);
    final activityKv = _MemActivityKv();
    final activityStore = LocalDailyStepActivityStore(store: activityKv);
    final prefsStore = LocalStepTrackingPreferencesStore(store: _MemPrefsKv());
    await prefsStore.setEnabled(ownerUserId: _ownerA, enabled: true);

    final sensor = _FakeSensorSource();
    addTearDown(sensor.close);

    final repo = FakeDailyStepsRepository(now: now)
      ..recordReadFailure = DailyStepsFailureKind.unavailable
      ..saveRecordFailure = DailyStepsFailureKind.unavailable;

    final sync = AutomaticStepSyncCoordinator(
      repository: repo,
      checkpointStore: LocalStepCheckpointStore(store: _MemCheckpointKv()),
      syncQueueStore: LocalStepSyncQueueStore(store: _MemQueueKv()),
      clock: () => now,
    );
    final controller = AutomaticStepTrackerController(
      sensorSource: sensor,
      preferencesStore: prefsStore,
      syncCoordinator: sync,
      clock: () => now,
      activityStore: activityStore,
    );
    addTearDown(controller.dispose);

    final bucketStart = DateTime(2026, 12, 28, 9, 10, 0);
    final bucketEnd = bucketStart.add(const Duration(seconds: 28));
    final compactedEntry = BufferedStepReading(
      sequence: 1,
      ownerUserId: _ownerA,
      readingId: '$_ownerA:1',
      bootEpochMs: bucketEnd.millisecondsSinceEpoch - 50000,
      firstTimestamp: bucketStart,
      reading: StepSensorReading(
        sensorKind: StepSensorKind.stepDetector,
        rawValue: 1.0,
        eventCount: 42,
        timestamp: bucketEnd,
        elapsedRealtimeMs: 50000,
      ),
    );
    sensor.addBuffered(_ownerA, compactedEntry);

    await controller.syncWithAuthSession(
      status: AuthSessionStatus.authenticated,
      userId: _ownerA,
      generation: 1,
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));

    final recovered = controller.currentActivity;
    expect(recovered, isNotNull);
    expect(recovered!.hourlySteps[9], 42);
    expect(recovered.totalTrackedSteps, 42);
    expect(
      recovered.estimatedWalkingDuration.inSeconds,
      inInclusiveRange(28, 29),
    );

    // Replaying the exact same buffered readingId must never double-count.
    sensor.addBuffered(_ownerA, compactedEntry);
    await controller.syncWithAuthSession(
      status: AuthSessionStatus.authenticated,
      userId: _ownerA,
      generation: 1,
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(controller.currentActivity?.hourlySteps[9], 42);
    expect(controller.currentActivity?.totalTrackedSteps, 42);

    // Verify persisted to LocalDailyStepActivityStore.
    final persisted = await activityStore.loadForDate(
      ownerUserId: _ownerA,
      calendarDate: now,
    );
    expect(
      (persisted as StepActivityStoreSuccess<DailyStepActivity?>)
          .value
          ?.hourlySteps[9],
      42,
    );

    // Switching to owner B clears owner A's in-memory activity strictly.
    await controller.syncWithAuthSession(
      status: AuthSessionStatus.authenticated,
      userId: _ownerB,
      generation: 2,
    );
    expect(controller.currentActivity, isNull);
    final ownerBPersisted = await activityStore.loadForDate(
      ownerUserId: _ownerB,
      calendarDate: now,
    );
    expect(
      (ownerBPersisted as StepActivityStoreSuccess<DailyStepActivity?>).value,
      isNull,
    );
  });

  test('SupabaseDailyStepsRepository upserts goal history idempotently and surfaces offline errors', () async {
    final gateway = FakeDailyStepsGateway();
    final repo = SupabaseDailyStepsRepository(gateway);
    final effectiveDate = DateTime(2026, 12, 8);

    final first = await repo.saveGoalHistory(
      StepGoalHistoryDraft(effectiveDate: effectiveDate, dailyTarget: 8000),
    );
    expect(first, isA<DailyStepsSuccess<StepGoalHistoryEntry>>());
    expect(gateway.goalHistory.length, 1);

    // Repeating save for the same date updates in place instead of duplicating.
    final retry = await repo.saveGoalHistory(
      StepGoalHistoryDraft(effectiveDate: effectiveDate, dailyTarget: 9500),
    );
    expect(retry, isA<DailyStepsSuccess<StepGoalHistoryEntry>>());
    expect(gateway.goalHistory.length, 1);
    expect(
      (retry as DailyStepsSuccess<StepGoalHistoryEntry>).value.dailyTarget,
      9500,
    );

    gateway.failure = const DailyStepsGatewayException(
      DailyStepsGatewayFailureKind.unavailable,
    );
    final offline = await repo.saveGoalHistory(
      StepGoalHistoryDraft(effectiveDate: effectiveDate, dailyTarget: 10000),
    );
    expect(
      (offline as DailyStepsFailure<StepGoalHistoryEntry>).kind,
      DailyStepsFailureKind.unavailable,
    );
  });
}
