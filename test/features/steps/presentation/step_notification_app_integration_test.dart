import 'dart:async';

import 'package:fittrack/app/fit_track_app.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/steps/data/automatic_step_sync_coordinator.dart';
import 'package:fittrack/features/steps/data/local_step_checkpoint_store.dart';
import 'package:fittrack/features/steps/data/local_step_tracking_preferences_store.dart';
import 'package:fittrack/features/steps/domain/step_notification_service.dart';
import 'package:fittrack/features/steps/domain/step_sensor_source.dart';
import 'package:fittrack/features/steps/domain/step_tracking_models.dart';
import 'package:fittrack/features/steps/presentation/automatic_step_tracker_controller.dart';
import 'package:fittrack/features/steps/presentation/automatic_step_tracker_scope.dart';
import 'package:fittrack/features/steps/presentation/daily_steps_page.dart';
import 'package:fittrack/features/steps/presentation/step_notification_coordinator.dart';
import 'package:fittrack/features/steps/presentation/step_notification_coordinator_scope.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../fakes/fake_appearance_preference_repository.dart';
import '../../../fakes/fake_auth_repository.dart';
import '../support/fake_daily_steps_repository.dart';
import '../support/pump_until_complete.dart';

const _ownerA = fakeStepsOwner;
const _ownerB = '123e4567-e89b-42d3-a456-426614174088';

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
  int openSettingsCalls = 0;

  @override
  Future<StepSensorCapabilities> getCapabilities() async => capabilities;

  @override
  Future<StepPermissionState> checkPermission() async => permission;

  @override
  Future<StepPermissionState> requestPermission() async => permission;

  @override
  Future<bool> openAppSettings() async {
    openSettingsCalls++;
    return true;
  }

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

class _FakeNotificationService implements StepNotificationService {
  _FakeNotificationService({
    StepNotificationPermissionResult? initialPermission,
  }) : permissionResult = initialPermission ?? _granted;

  static const _granted = StepNotificationPermissionResult(
    state: StepNotificationPermissionState.granted,
    notificationsEnabled: true,
    runtimePermissionGranted: true,
    canShowNotification: true,
  );

  StepNotificationPermissionResult permissionResult;
  Future<StepNotificationPermissionResult> Function()? onRequestPermission;
  Future<StepNotificationPermissionResult> Function()? onCheckPermission;

  final List<String> events = <String>[];
  final List<StepNotificationPayload> shownPayloads =
      <StepNotificationPayload>[];
  int checkCalls = 0;
  int requestCalls = 0;
  int cancelCalls = 0;

  @override
  Future<StepNotificationPermissionResult> checkPermission() async {
    checkCalls++;
    events.add('check');
    if (onCheckPermission != null) return onCheckPermission!();
    return permissionResult;
  }

  @override
  Future<StepNotificationPermissionResult> requestPermission() async {
    requestCalls++;
    events.add('request');
    if (onRequestPermission != null) return onRequestPermission!();
    return permissionResult;
  }

  @override
  Future<StepNotificationUpdateResult> showOrUpdate(
    StepNotificationPayload payload,
  ) async {
    events.add('show:${payload.body}');
    shownPayloads.add(payload);
    if (!permissionResult.canShowNotification) {
      return StepNotificationUpdateResult(
        shown: false,
        deduplicated: false,
        notificationsEnabled: permissionResult.notificationsEnabled,
        permissionState: permissionResult.state,
      );
    }
    return StepNotificationUpdateResult(
      shown: true,
      deduplicated: false,
      notificationsEnabled: true,
      permissionState: permissionResult.state,
    );
  }

  @override
  Future<bool> cancel() async {
    cancelCalls++;
    events.add('cancel');
    return true;
  }
}

StepSensorReading _reading(int rawValue, int offsetSeconds) {
  final now = DateTime.now();
  final base = DateTime(now.year, now.month, now.day, 12, 0);
  return StepSensorReading(
    sensorKind: StepSensorKind.stepCounter,
    rawValue: rawValue.toDouble(),
    timestamp: base.add(Duration(seconds: offsetSeconds)),
    elapsedRealtimeMs: 1000 + offsetSeconds * 1000,
  );
}

class _StubAppTracker extends ChangeNotifier
    implements AutomaticStepTrackerController {
  _StubAppTracker(this._snapshot);

  AutomaticStepTrackingSnapshot _snapshot;
  final List<bool> foregroundCalls = <bool>[];
  final List<AppLifecycleState> lifecycleCalls = <AppLifecycleState>[];
  int bindCalls = 0;

  @override
  AutomaticStepTrackingSnapshot get snapshot => _snapshot;

  @override
  void bindAuthController(AuthSessionController? authController) {
    bindCalls++;
  }

  @override
  Future<void> handleAppLifecycleState(AppLifecycleState state) async {
    lifecycleCalls.add(state);
    switch (state) {
      case AppLifecycleState.resumed:
        await setForeground(true);
      case AppLifecycleState.inactive:
        // Transient system UI must preserve current foreground/tracking state.
        return;
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        await setForeground(false);
      case AppLifecycleState.detached:
        final retainBackground =
            _snapshot.ownerUserId != null &&
            _snapshot.isBackgroundTrackingActive &&
            _snapshot.isEnabled &&
            _snapshot.permissionState.isAllowed &&
            !_snapshot.isRolloverBlocked;
        final nextListening = retainBackground && _snapshot.isListening;
        _snapshot = AutomaticStepTrackingSnapshot(
          ownerUserId: _snapshot.ownerUserId,
          activeDate: _snapshot.activeDate,
          initialized: _snapshot.initialized,
          isEnabled: _snapshot.isEnabled,
          isListening: nextListening,
          isForeground: false,
          isBackgroundTrackingActive: retainBackground,
          capabilities: _snapshot.capabilities,
          permissionState: _snapshot.permissionState,
          status: nextListening
              ? StepTrackingStatus.listening
              : StepTrackingStatus.idle,
          activeSensor: _snapshot.activeSensor,
          todaySteps: _snapshot.todaySteps,
          isManualBaseline: _snapshot.isManualBaseline,
          hasPendingSync: _snapshot.hasPendingSync,
          pendingPriorDayDate: _snapshot.pendingPriorDayDate,
          pendingPriorDaySteps: _snapshot.pendingPriorDaySteps,
          checkpointUpdatedAt: _snapshot.checkpointUpdatedAt,
          lastSyncedUpdatedAt: _snapshot.lastSyncedUpdatedAt,
          manualBaselineUpdatedAt: _snapshot.manualBaselineUpdatedAt,
          errorMessage: _snapshot.errorMessage,
        );
        notifyListeners();
    }
  }

  @override
  Future<void> setForeground(
    bool foreground, {
    bool forceResumeRecovery = false,
  }) async {
    foregroundCalls.add(foreground);
    _snapshot = AutomaticStepTrackingSnapshot(
      ownerUserId: _snapshot.ownerUserId,
      activeDate: _snapshot.activeDate,
      initialized: _snapshot.initialized,
      isEnabled: _snapshot.isEnabled,
      isListening: _snapshot.isEnabled && foreground,
      isForeground: foreground,
      isBackgroundTrackingActive: _snapshot.isBackgroundTrackingActive,
      capabilities: _snapshot.capabilities,
      permissionState: _snapshot.permissionState,
      status: _snapshot.isEnabled && foreground
          ? StepTrackingStatus.listening
          : StepTrackingStatus.idle,
      activeSensor: _snapshot.activeSensor,
      todaySteps: _snapshot.todaySteps,
    );
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _sendLifecycleAndWaitForTracker(
  WidgetTester tester,
  AutomaticStepTrackerController tracker,
  AppLifecycleState state,
  bool Function(AutomaticStepTrackingSnapshot snapshot) predicate, {
  required String description,
  int maxPumps = 64,
}) async {
  tester.binding.handleAppLifecycleStateChanged(state);
  for (var i = 0; i < maxPumps && !predicate(tracker.snapshot); i++) {
    await tester.pump();
  }
  expect(
    predicate(tracker.snapshot),
    isTrue,
    reason: 'Timed out waiting for $description.',
  );
}

void main() {
  group('FitTrackApp — step notification ownership, lifecycle, and isolation', () {
    test('tracks real controller lifecycle, permission revocation, disable, owner isolation, sign-out, and disposal cancellation in one zone', () async {
      final stepsRepo = FakeDailyStepsRepository();
      final sensor = _FakeSensorSource();
      final prefsKv = _MemPrefsKv();
      final checkpointKv = _MemCheckpointKv();
      final notificationService = _FakeNotificationService();
      final tracker = AutomaticStepTrackerController(
        sensorSource: sensor,
        preferencesStore: LocalStepTrackingPreferencesStore(store: prefsKv),
        syncCoordinator: AutomaticStepSyncCoordinator(
          repository: stepsRepo,
          checkpointStore: LocalStepCheckpointStore(store: checkpointKv),
        ),
      );
      final coordinator = StepNotificationCoordinator(
        tracker: tracker,
        notificationService: notificationService,
      );

      try {
        // 1. Initial controller/coordinator setup.
        await tracker.syncWithAuthSession(
          status: AuthSessionStatus.authenticated,
          userId: _ownerA,
          generation: 1,
        );
        await coordinator.waitForPendingUpdates();
        expect(notificationService.shownPayloads, isEmpty);
        expect(notificationService.requestCalls, 0);

        // 2. Enable tracking.
        await tracker.enable();
        await coordinator.waitForPendingUpdates();
        expect(notificationService.shownPayloads, isNotEmpty);
        expect(
          notificationService.shownPayloads.last.body,
          StepNotificationPayload.fallbackBody,
        );
        expect(notificationService.requestCalls, 0);

        // 3. Emit sensor readings and verify notification count/body (no PII).
        sensor.emit(_reading(100, 0));
        sensor.emit(_reading(145, 5));
        await tracker.waitForPendingReadings();
        await coordinator.waitForPendingUpdates();
        expect(
          notificationService.shownPayloads.last.body,
          '45 steps · Est. 0.03 km',
        );
        expect(notificationService.shownPayloads.last.stepCount, 45);
        expect(
          notificationService.shownPayloads.last.title,
          isNot(contains(_ownerA)),
        );
        expect(
          notificationService.shownPayloads.last.body,
          isNot(contains(_ownerA)),
        );

        // 4. Transition to inactive and verify notification stays posted.
        final cancelsBeforePause = notificationService.cancelCalls;
        final showsBeforePause = notificationService.shownPayloads.length;
        await tracker.setForeground(false);
        await coordinator.waitForPendingUpdates();
        expect(tracker.snapshot.isForeground, isFalse);
        expect(tracker.snapshot.isListening, isFalse);
        expect(notificationService.cancelCalls, cancelsBeforePause);
        expect(notificationService.shownPayloads.length, showsBeforePause);
        expect(
          notificationService.shownPayloads.last.body,
          '45 steps · Est. 0.03 km',
        );

        // 5. Transition to paused and verify notification still stays posted.
        await tracker.setForeground(false);
        await coordinator.waitForPendingUpdates();
        expect(notificationService.cancelCalls, cancelsBeforePause);
        expect(notificationService.shownPayloads.length, showsBeforePause);

        // 6. Resume with unchanged count and verify no unnecessary cancel or repost.
        final checksBeforeResume = notificationService.checkCalls;
        final showsBeforeResume = notificationService.shownPayloads.length;
        final resumeRefresh = coordinator.refreshPermission();
        await tracker.setForeground(true);
        await resumeRefresh;
        await coordinator.waitForPendingUpdates();
        expect(tracker.snapshot.isForeground, isTrue);
        expect(tracker.snapshot.isListening, isTrue);
        expect(notificationService.checkCalls, checksBeforeResume + 1);
        expect(notificationService.requestCalls, 0);
        expect(notificationService.cancelCalls, cancelsBeforePause);
        expect(notificationService.shownPayloads.length, showsBeforeResume);
        expect(
          notificationService.shownPayloads.last.body,
          '45 steps · Est. 0.03 km',
        );

        // 7. Pause, revoke permission, and verify notification cancels while tracking stays active.
        final cancelsBeforeRevoke = notificationService.cancelCalls;
        await tracker.setForeground(false);
        await coordinator.waitForPendingUpdates();
        expect(notificationService.cancelCalls, cancelsBeforeRevoke);

        notificationService.permissionResult =
            const StepNotificationPermissionResult(
              state: StepNotificationPermissionState.denied,
              notificationsEnabled: true,
              runtimePermissionGranted: false,
              canShowNotification: false,
            );
        final showsBeforeRevokedResume =
            notificationService.shownPayloads.length;
        final revokedResumeRefresh = coordinator.refreshPermission();
        await tracker.setForeground(true);
        await revokedResumeRefresh;
        await coordinator.waitForPendingUpdates();
        expect(notificationService.cancelCalls, cancelsBeforeRevoke + 1);
        expect(
          notificationService.shownPayloads.length,
          showsBeforeRevokedResume,
        );
        expect(tracker.snapshot.isListening, isTrue);
        expect(notificationService.requestCalls, 0);

        // 8. Explicitly restore permission and verify notification posting resumes.
        notificationService.permissionResult =
            const StepNotificationPermissionResult(
              state: StepNotificationPermissionState.granted,
              notificationsEnabled: true,
              runtimePermissionGranted: true,
              canShowNotification: true,
            );
        final showsBeforeRestore = notificationService.shownPayloads.length;
        await coordinator.refreshPermission();
        await coordinator.waitForPendingUpdates();
        expect(
          notificationService.shownPayloads.length,
          showsBeforeRestore + 1,
        );
        expect(
          notificationService.shownPayloads.last.body,
          '45 steps · Est. 0.03 km',
        );

        // 9. Disable tracking and verify cancellation.
        final cancelsBeforeDisable = notificationService.cancelCalls;
        await tracker.disable();
        await coordinator.waitForPendingUpdates();
        expect(notificationService.cancelCalls, cancelsBeforeDisable + 1);

        // 10. Re-enable tracking and verify notification restoration.
        final showsBeforeReenable = notificationService.shownPayloads.length;
        await tracker.enable();
        await coordinator.waitForPendingUpdates();
        expect(
          notificationService.shownPayloads.length,
          showsBeforeReenable + 1,
        );
        expect(
          notificationService.shownPayloads.last.body,
          '45 steps · Est. 0.03 km',
        );

        // 11. Switch owner A -> B and verify owner isolation.
        final cancelsBeforeSwitch = notificationService.cancelCalls;
        final showsBeforeSwitch = notificationService.shownPayloads.length;
        await tracker.syncWithAuthSession(
          status: AuthSessionStatus.authenticated,
          userId: _ownerB,
          generation: 2,
        );
        await coordinator.waitForPendingUpdates();
        expect(notificationService.cancelCalls, cancelsBeforeSwitch + 1);
        expect(notificationService.shownPayloads.length, showsBeforeSwitch);

        // 12. Enable owner B (no owner A count leaks), then sign out B -> null and verify cancellation.
        await tracker.enable();
        await coordinator.waitForPendingUpdates();
        expect(
          notificationService.shownPayloads.last.body,
          StepNotificationPayload.fallbackBody,
        );
        expect(notificationService.shownPayloads.last.stepCount, isNull);
        final cancelsBeforeSignOut = notificationService.cancelCalls;
        await tracker.syncWithAuthSession(
          status: AuthSessionStatus.unauthenticated,
          userId: null,
          generation: 3,
        );
        await coordinator.waitForPendingUpdates();
        expect(notificationService.cancelCalls, cancelsBeforeSignOut + 1);

        // 13. Re-attach owner A (persisted enabled preference restores tracking and notification).
        final showsBeforeReattach = notificationService.shownPayloads.length;
        await tracker.syncWithAuthSession(
          status: AuthSessionStatus.authenticated,
          userId: _ownerA,
          generation: 4,
        );
        await coordinator.waitForPendingUpdates();
        expect(tracker.snapshot.isListening, isTrue);
        expect(
          notificationService.shownPayloads.length,
          showsBeforeReattach + 1,
        );
        expect(
          notificationService.shownPayloads.last.body,
          '45 steps · Est. 0.03 km',
        );

        // 14. Dispose coordinator and verify final queued cancellation completes.
        final cancelsBeforeDispose = notificationService.cancelCalls;
        coordinator.dispose();
        await coordinator.waitForPendingUpdates();
        expect(coordinator.isDisposed, isTrue);
        expect(notificationService.cancelCalls, cancelsBeforeDispose + 1);

        // 15. Post-disposal emissions and operations do not recreate notifications.
        final checksAfterDispose = notificationService.checkCalls;
        final showsAfterDispose = notificationService.shownPayloads.length;
        final cancelsAfterDispose = notificationService.cancelCalls;
        sensor.emit(_reading(300, 10));
        await tracker.waitForPendingReadings();
        expect(
          await coordinator.refreshPermission(),
          const StepNotificationPermissionResult.unavailable(),
        );
        expect(
          await coordinator.requestPermission(),
          const StepNotificationPermissionResult.unavailable(),
        );
        await coordinator.waitForPendingUpdates();
        expect(notificationService.checkCalls, checksAfterDispose);
        expect(notificationService.shownPayloads.length, showsAfterDispose);
        expect(notificationService.cancelCalls, cancelsAfterDispose);
      } finally {
        coordinator.dispose();
        tracker.dispose();
        await sensor.close();
      }
    });

    test('updates notification promptly for live steps while AppLifecycleState.inactive (notification shade open)', () async {
      final stepsRepo = FakeDailyStepsRepository();
      final sensor = _FakeSensorSource();
      final prefsKv = _MemPrefsKv();
      final checkpointKv = _MemCheckpointKv();
      final notificationService = _FakeNotificationService();
      final tracker = AutomaticStepTrackerController(
        sensorSource: sensor,
        preferencesStore: LocalStepTrackingPreferencesStore(store: prefsKv),
        syncCoordinator: AutomaticStepSyncCoordinator(
          repository: stepsRepo,
          checkpointStore: LocalStepCheckpointStore(store: checkpointKv),
        ),
      );
      final coordinator = StepNotificationCoordinator(
        tracker: tracker,
        notificationService: notificationService,
      );

      try {
        await tracker.syncWithAuthSession(
          status: AuthSessionStatus.authenticated,
          userId: _ownerA,
          generation: 1,
        );
        await tracker.enable();
        sensor.emit(_reading(100, 0));
        sensor.emit(_reading(110, 5));
        await tracker.waitForPendingReadings();
        await coordinator.waitForPendingUpdates();
        expect(
          notificationService.shownPayloads.last.body,
          '10 steps · Est. 0.01 km',
        );

        // User opens notification shade -> Flutter enters AppLifecycleState.inactive.
        await tracker.handleAppLifecycleState(AppLifecycleState.inactive);
        final cancelsBeforeWalk = notificationService.cancelCalls;

        // Live steps continue arriving while shade stays open.
        sensor.emit(_reading(125, 10));
        await tracker.waitForPendingReadings();
        await coordinator.waitForPendingUpdates();
        sensor.emit(_reading(138, 15));
        await tracker.waitForPendingReadings();
        await coordinator.waitForPendingUpdates();

        expect(tracker.snapshot.isForeground, isTrue);
        expect(tracker.snapshot.isListening, isTrue);
        expect(tracker.snapshot.todaySteps, 38);
        expect(notificationService.cancelCalls, cancelsBeforeWalk);
        expect(
          notificationService.shownPayloads.map((p) => p.body).toList(),
          containsAllInOrder(<String>[
            '25 steps · Est. 0.02 km',
            '38 steps · Est. 0.03 km',
          ]),
        );

        // Closing the shade transitions back to resumed cleanly without losing the live count.
        await tracker.handleAppLifecycleState(AppLifecycleState.resumed);
        await coordinator.waitForPendingUpdates();
        expect(tracker.snapshot.todaySteps, 38);
        expect(
          notificationService.shownPayloads.last.body,
          '38 steps · Est. 0.03 km',
        );
      } finally {
        coordinator.dispose();
        tracker.dispose();
        await sensor.close();
      }
    });

    testWidgets(
      'creates one coordinator tied to app-owned tracker, forwards lifecycle events, and removes observer on unmount',
      (tester) async {
        final authRepo = FakeAuthRepository(
          initialStatus: AuthSessionStatus.authenticated,
          initialUserId: _ownerA,
        );
        final stepsRepo = FakeDailyStepsRepository();
        final sensor = _FakeSensorSource();
        final prefsKv = _MemPrefsKv();
        final checkpointKv = _MemCheckpointKv();
        final notificationService = _FakeNotificationService();
        final appearanceRepo = FakeAppearancePreferenceRepository();

        addTearDown(authRepo.changes.close);
        addTearDown(sensor.close);

        try {
          await tester.pumpWidget(
            FitTrackApp(
              authRepository: authRepo,
              dailyStepsRepository: stepsRepo,
              stepSensorSource: sensor,
              stepCheckpointStore: LocalStepCheckpointStore(
                store: checkpointKv,
              ),
              stepTrackingPreferencesStore: LocalStepTrackingPreferencesStore(
                store: prefsKv,
              ),
              stepNotificationService: notificationService,
              appearancePreferenceRepository: appearanceRepo,
            ),
          );
          await tester.pump();
          await tester.pump();

          final context = tester.element(find.byType(MaterialApp));
          final tracker = AutomaticStepTrackerScope.maybeOf(context);
          final coordinator = StepNotificationCoordinatorScope.maybeOf(context);
          expect(tracker, isNotNull);
          expect(coordinator, isNotNull);

          await pumpUntilComplete(
            tester,
            coordinator!.waitForPendingUpdates(),
            description: 'initial coordinator settle',
          );

          // Rebuilding exposes the exact same app-owned tracker and coordinator instances.
          await tester.pump();
          final nextContext = tester.element(find.byType(MaterialApp));
          expect(
            identical(
              StepNotificationCoordinatorScope.maybeOf(nextContext),
              coordinator,
            ),
            isTrue,
          );
          expect(
            identical(AutomaticStepTrackerScope.maybeOf(nextContext), tracker),
            isTrue,
          );
          expect(tracker!.snapshot.isListening, isFalse);
          expect(notificationService.requestCalls, 0);

          // Tracking stays disabled (no active broadcast subscription), while lifecycle events forward cleanly.
          await _sendLifecycleAndWaitForTracker(
            tester,
            tracker,
            AppLifecycleState.inactive,
            (snapshot) => snapshot.isForeground && !snapshot.isListening,
            description: 'app-owned tracker inactive state',
          );
          await tester.pump();
          expect(tracker.snapshot.isForeground, isTrue);
          expect(tracker.snapshot.isListening, isFalse);
          await _sendLifecycleAndWaitForTracker(
            tester,
            tracker,
            AppLifecycleState.paused,
            (snapshot) => !snapshot.isForeground && !snapshot.isListening,
            description: 'app-owned tracker paused state',
          );
          // Allow the repeated paused transition's asynchronous shutdown to settle
          // in FakeAsync before issuing resume.
          await tester.pump();
          await tester.pump();
          expect(tracker.snapshot.isForeground, isFalse);
          expect(tracker.snapshot.isListening, isFalse);

          final checksBeforeResume = notificationService.checkCalls;
          await _sendLifecycleAndWaitForTracker(
            tester,
            tracker,
            AppLifecycleState.resumed,
            (snapshot) => snapshot.isForeground && !snapshot.isListening,
            description: 'app-owned tracker resumed state',
          );
          await pumpUntilComplete(
            tester,
            coordinator.waitForPendingUpdates(),
            description: 'coordinator after app-owned resume',
          );
          expect(tracker.snapshot.isForeground, isTrue);
          expect(tracker.snapshot.isListening, isFalse);
          expect(notificationService.checkCalls, checksBeforeResume + 1);
          expect(notificationService.requestCalls, 0);

          // Unmounting disposes the coordinator and removes the lifecycle observer.
          final checksBeforeUnmount = notificationService.checkCalls;
          await tester.pumpWidget(const SizedBox.shrink());
          await pumpUntilComplete(
            tester,
            coordinator.waitForPendingUpdates(),
            description: 'coordinator settle after unmount',
          );
          expect(coordinator.isDisposed, isTrue);

          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.paused,
          );
          await tester.pump();
          expect(tracker.snapshot.isForeground, isTrue);
          expect(notificationService.checkCalls, checksBeforeUnmount);
          expect(
            await coordinator.refreshPermission(),
            const StepNotificationPermissionResult.unavailable(),
          );
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
        }
      },
    );

    testWidgets(
      'unmounting FitTrackApp completes final queued notification cancellation without active broadcast streams',
      (tester) async {
        final authRepo = FakeAuthRepository(
          initialStatus: AuthSessionStatus.authenticated,
          initialUserId: _ownerA,
        );
        final notificationService = _FakeNotificationService();
        final stubTracker = _StubAppTracker(
          AutomaticStepTrackingSnapshot(
            ownerUserId: _ownerA,
            activeDate: DateTime.utc(2026, 12, 28),
            initialized: true,
            isEnabled: true,
            isListening: true,
            isForeground: true,
            permissionState: StepPermissionState.granted,
            status: StepTrackingStatus.listening,
            todaySteps: 45,
          ),
        );
        final appearanceRepo = FakeAppearancePreferenceRepository();

        addTearDown(authRepo.changes.close);
        addTearDown(stubTracker.dispose);

        try {
          await tester.pumpWidget(
            FitTrackApp(
              authRepository: authRepo,
              automaticStepTrackerController: stubTracker,
              stepNotificationService: notificationService,
              appearancePreferenceRepository: appearanceRepo,
            ),
          );
          await tester.pump();
          await tester.pump();

          final context = tester.element(find.byType(MaterialApp));
          final coordinator = StepNotificationCoordinatorScope.maybeOf(context);
          expect(coordinator, isNotNull);
          expect(stubTracker.bindCalls, 1);

          await pumpUntilComplete(
            tester,
            coordinator!.waitForPendingUpdates(),
            description: 'initial active notification post',
          );
          expect(notificationService.shownPayloads, hasLength(1));
          expect(
            notificationService.shownPayloads.last.body,
            '45 steps · Est. 0.03 km',
          );
          expect(notificationService.cancelCalls, 0);

          // Lifecycle callbacks forward to tracker without cancelling or reposting the notification.
          await _sendLifecycleAndWaitForTracker(
            tester,
            stubTracker,
            AppLifecycleState.inactive,
            (snapshot) => snapshot.isForeground && snapshot.isListening,
            description: 'stub tracker inactive state',
          );
          expect(stubTracker.lifecycleCalls, const <AppLifecycleState>[
            AppLifecycleState.inactive,
          ]);
          expect(stubTracker.foregroundCalls, isEmpty);
          await _sendLifecycleAndWaitForTracker(
            tester,
            stubTracker,
            AppLifecycleState.hidden,
            (snapshot) => !snapshot.isForeground && !snapshot.isListening,
            description: 'stub tracker hidden state',
          );
          await _sendLifecycleAndWaitForTracker(
            tester,
            stubTracker,
            AppLifecycleState.paused,
            (snapshot) => !snapshot.isForeground && !snapshot.isListening,
            description: 'stub tracker paused state',
          );
          await pumpUntilComplete(
            tester,
            coordinator.waitForPendingUpdates(),
            description:
                'coordinator settle after inactive, hidden, and paused',
          );
          expect(stubTracker.foregroundCalls, const <bool>[false, false]);
          expect(notificationService.cancelCalls, 0);
          expect(notificationService.shownPayloads, hasLength(1));

          await _sendLifecycleAndWaitForTracker(
            tester,
            stubTracker,
            AppLifecycleState.resumed,
            (snapshot) => snapshot.isForeground && snapshot.isListening,
            description: 'stub tracker resumed state',
          );
          await pumpUntilComplete(
            tester,
            coordinator.waitForPendingUpdates(),
            description: 'coordinator settle after resume',
          );
          expect(stubTracker.lifecycleCalls, const <AppLifecycleState>[
            AppLifecycleState.inactive,
            AppLifecycleState.hidden,
            AppLifecycleState.paused,
            AppLifecycleState.resumed,
          ]);
          expect(stubTracker.foregroundCalls, const <bool>[false, false, true]);
          expect(notificationService.cancelCalls, 0);
          expect(notificationService.shownPayloads, hasLength(1));
          expect(
            notificationService.shownPayloads.last.body,
            '45 steps · Est. 0.03 km',
          );

          // Unmounting FitTrackApp disposes its owned coordinator and finishes final cancellation.
          await tester.pumpWidget(const SizedBox.shrink());
          await pumpUntilComplete(
            tester,
            coordinator.waitForPendingUpdates(),
            description: 'final queued notification cancellation on unmount',
          );
          expect(coordinator.isDisposed, isTrue);
          expect(notificationService.cancelCalls, 1);

          // Lifecycle observer has been removed.
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.paused,
          );
          await tester.pump();
          expect(stubTracker.lifecycleCalls, const <AppLifecycleState>[
            AppLifecycleState.inactive,
            AppLifecycleState.hidden,
            AppLifecycleState.paused,
            AppLifecycleState.resumed,
          ]);
          expect(stubTracker.foregroundCalls, const <bool>[false, false, true]);
          expect(notificationService.cancelCalls, 1);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
        }
      },
    );
  });

  group('DailyStepsPage — minimal explicit notification permission UX', () {
    testWidgets(
      'requests notification permission only on explicit tap, coalesces taps, and keeps tracking active when denied',
      (tester) async {
        final stepsRepo = FakeDailyStepsRepository();
        final sensor = _FakeSensorSource();
        final prefsKv = _MemPrefsKv();
        final checkpointKv = _MemCheckpointKv();
        final requestCompleter = Completer<StepNotificationPermissionResult>();
        final notificationService = _FakeNotificationService(
          initialPermission: const StepNotificationPermissionResult(
            state: StepNotificationPermissionState.denied,
            notificationsEnabled: true,
            runtimePermissionGranted: false,
            canShowNotification: false,
          ),
        )..onRequestPermission = () => requestCompleter.future;

        final tracker = AutomaticStepTrackerController(
          sensorSource: sensor,
          preferencesStore: LocalStepTrackingPreferencesStore(store: prefsKv),
          syncCoordinator: AutomaticStepSyncCoordinator(
            repository: stepsRepo,
            checkpointStore: LocalStepCheckpointStore(store: checkpointKv),
          ),
        );
        final coordinator = StepNotificationCoordinator(
          tracker: tracker,
          notificationService: notificationService,
        );

        addTearDown(sensor.close);
        try {
          await pumpUntilComplete(
            tester,
            tracker.syncWithAuthSession(
              status: AuthSessionStatus.authenticated,
              userId: _ownerA,
              generation: 1,
            ),
            description: 'tracker init',
          );
          await pumpUntilComplete(
            tester,
            tracker.enable(),
            description: 'enable tracker',
          );
          await pumpUntilComplete(
            tester,
            coordinator.waitForPendingUpdates(),
            description: 'coordinator initial denied check',
          );

          await tester.pumpWidget(
            FitTrackMotionScope(
              config: const FitTrackMotionConfig(reducedMotion: true),
              child: AutomaticStepTrackerScope(
                controller: tracker,
                child: StepNotificationCoordinatorScope(
                  coordinator: coordinator,
                  child: MaterialApp(
                    theme: AppTheme.light,
                    home: DailyStepsPage(
                      repository: stepsRepo,
                      trackingController: tracker,
                      notificationCoordinator: coordinator,
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          // Permission was NEVER requested automatically.
          expect(notificationService.requestCalls, 0);
          // Automatic tracking continues working normally despite denied notification permission.
          expect(find.text('Active (foreground)'), findsOneWidget);
          expect(
            find.byKey(const Key('automatic_steps_notification_detail')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('automatic_steps_notification_request')),
            findsOneWidget,
          );

          // Explicit user tap requests permission exactly once.
          final requestButton = find.byKey(
            const Key('automatic_steps_notification_request'),
          );
          await tester.ensureVisible(requestButton);
          await tester.pumpAndSettle();
          await tester.tap(requestButton);
          await tester.pump();
          expect(notificationService.requestCalls, 1);

          // Resolving as granted refreshes coordinator state, hides prompt, and posts notification.
          const granted = StepNotificationPermissionResult(
            state: StepNotificationPermissionState.granted,
            notificationsEnabled: true,
            runtimePermissionGranted: true,
            canShowNotification: true,
          );
          notificationService.permissionResult = granted;
          requestCompleter.complete(granted);
          await pumpUntilComplete(
            tester,
            coordinator.waitForPendingUpdates(),
            description: 'coordinator after granted request',
          );
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('automatic_steps_notification_detail')),
            findsNothing,
          );
          expect(notificationService.shownPayloads, isNotEmpty);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          coordinator.dispose();
          tracker.dispose();
        }
      },
    );

    testWidgets(
      'shows Android app settings guidance without request button when notifications are permanently denied',
      (tester) async {
        final stepsRepo = FakeDailyStepsRepository();
        final sensor = _FakeSensorSource();
        final notificationService = _FakeNotificationService(
          initialPermission: const StepNotificationPermissionResult(
            state: StepNotificationPermissionState.permanentlyDenied,
            notificationsEnabled: true,
            runtimePermissionGranted: false,
            canShowNotification: false,
          ),
        );

        final tracker = AutomaticStepTrackerController(
          sensorSource: sensor,
          preferencesStore: LocalStepTrackingPreferencesStore(
            store: _MemPrefsKv(),
          ),
          syncCoordinator: AutomaticStepSyncCoordinator(
            repository: stepsRepo,
            checkpointStore: LocalStepCheckpointStore(
              store: _MemCheckpointKv(),
            ),
          ),
        );
        final coordinator = StepNotificationCoordinator(
          tracker: tracker,
          notificationService: notificationService,
        );

        addTearDown(sensor.close);
        try {
          await pumpUntilComplete(
            tester,
            tracker.syncWithAuthSession(
              status: AuthSessionStatus.authenticated,
              userId: _ownerA,
              generation: 1,
            ),
            description: 'tracker init permanently denied',
          );
          await pumpUntilComplete(
            tester,
            tracker.enable(),
            description: 'enable tracker permanently denied',
          );
          await pumpUntilComplete(
            tester,
            coordinator.waitForPendingUpdates(),
            description: 'coordinator permanently denied settle',
          );

          await tester.pumpWidget(
            FitTrackMotionScope(
              config: const FitTrackMotionConfig(reducedMotion: true),
              child: AutomaticStepTrackerScope(
                controller: tracker,
                child: StepNotificationCoordinatorScope(
                  coordinator: coordinator,
                  child: MaterialApp(
                    theme: AppTheme.light,
                    home: DailyStepsPage(
                      repository: stepsRepo,
                      trackingController: tracker,
                      notificationCoordinator: coordinator,
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('Active (foreground)'), findsOneWidget);
          expect(
            find.byKey(const Key('automatic_steps_notification_request')),
            findsNothing,
          );
          expect(
            find.byKey(const Key('automatic_steps_notification_open_settings')),
            findsOneWidget,
          );
          expect(find.textContaining('Android app settings'), findsOneWidget);

          final openSettingsButton = find.byKey(
            const Key('automatic_steps_notification_open_settings'),
          );
          await tester.ensureVisible(openSettingsButton);
          await tester.pumpAndSettle();
          await tester.tap(openSettingsButton);
          await tester.pump();
          expect(sensor.openSettingsCalls, 1);
          expect(notificationService.requestCalls, 0);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          coordinator.dispose();
          tracker.dispose();
        }
      },
    );
  });
}
