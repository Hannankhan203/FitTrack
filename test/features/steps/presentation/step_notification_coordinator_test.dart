import 'dart:async';

import 'package:fittrack/features/steps/domain/step_notification_service.dart';
import 'package:fittrack/features/steps/domain/step_tracking_models.dart';
import 'package:fittrack/features/steps/presentation/automatic_step_tracker_controller.dart';
import 'package:fittrack/features/steps/presentation/step_notification_coordinator.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeTracker extends ChangeNotifier
    implements AutomaticStepTrackerController {
  _FakeTracker(this._snapshot);

  AutomaticStepTrackingSnapshot _snapshot;
  final List<VoidCallback> _listeners = <VoidCallback>[];

  int get listenerCount => _listeners.length;

  @override
  AutomaticStepTrackingSnapshot get snapshot => _snapshot;

  @override
  void addListener(VoidCallback listener) {
    _listeners.add(listener);
    super.addListener(listener);
  }

  @override
  void removeListener(VoidCallback listener) {
    _listeners.remove(listener);
    super.removeListener(listener);
  }

  void emit(AutomaticStepTrackingSnapshot next) {
    _snapshot = next;
    notifyListeners();
  }

  @override
  void dispose() {
    _listeners.clear();
    super.dispose();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeNotificationService implements StepNotificationService {
  _FakeNotificationService({
    StepNotificationPermissionResult? initialPermission,
  }) : permissionResult = initialPermission ?? _grantedPermission;

  static const _grantedPermission = StepNotificationPermissionResult(
    state: StepNotificationPermissionState.granted,
    notificationsEnabled: true,
    runtimePermissionGranted: true,
    canShowNotification: true,
  );

  StepNotificationPermissionResult permissionResult;
  bool throwOnCheck = false;
  bool throwOnShow = false;
  bool throwOnCancel = false;

  Future<StepNotificationPermissionResult> Function()? onCheckPermission;
  Future<StepNotificationUpdateResult> Function(
    StepNotificationPayload payload,
  )?
  onShowOrUpdate;
  Future<bool> Function()? onCancel;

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
    if (throwOnCheck) throw StateError('check failed');
    return permissionResult;
  }

  @override
  Future<StepNotificationPermissionResult> requestPermission() async {
    requestCalls++;
    events.add('request');
    return permissionResult;
  }

  @override
  Future<StepNotificationUpdateResult> showOrUpdate(
    StepNotificationPayload payload,
  ) async {
    events.add('show:${payload.body}');
    shownPayloads.add(payload);
    if (onShowOrUpdate != null) return onShowOrUpdate!(payload);
    if (throwOnShow) throw StateError('show failed');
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
    if (onCancel != null) return onCancel!();
    if (throwOnCancel) throw StateError('cancel failed');
    return true;
  }
}

AutomaticStepTrackingSnapshot _activeSnapshot({
  String? ownerUserId = '11111111-1111-4111-8111-111111111111',
  DateTime? activeDate,
  bool initialized = true,
  bool isEnabled = true,
  bool isListening = true,
  bool isForeground = true,
  StepPermissionState permissionState = StepPermissionState.granted,
  StepTrackingStatus status = StepTrackingStatus.listening,
  int? todaySteps = 250,
}) => AutomaticStepTrackingSnapshot(
  ownerUserId: ownerUserId,
  activeDate: activeDate ?? DateTime.utc(2026, 12, 28),
  initialized: initialized,
  isEnabled: isEnabled,
  isListening: isListening,
  isForeground: isForeground,
  permissionState: permissionState,
  status: status,
  todaySteps: todaySteps,
);

void main() {
  const ownerA = '11111111-1111-4111-8111-111111111111';
  const ownerB = '22222222-2222-4222-8222-222222222222';
  final today = DateTime.utc(2026, 12, 28);

  group('StepNotificationCoordinator — activation rules', () {
    test('does not post unless every activation condition is met', () async {
      final service = _FakeNotificationService();
      final tracker = _FakeTracker(
        _activeSnapshot(initialized: false, ownerUserId: ownerA),
      );
      final coordinator = StepNotificationCoordinator(
        tracker: tracker,
        notificationService: service,
      );
      addTearDown(coordinator.dispose);
      addTearDown(tracker.dispose);

      await coordinator.waitForPendingUpdates();
      expect(service.shownPayloads, isEmpty);

      // Signed out.
      tracker.emit(_activeSnapshot(ownerUserId: null));
      await coordinator.waitForPendingUpdates();
      expect(service.shownPayloads, isEmpty);

      // Missing activeDate.
      tracker.emit(
        AutomaticStepTrackingSnapshot(
          ownerUserId: ownerA,
          activeDate: null,
          initialized: true,
          isEnabled: true,
          isListening: true,
          isForeground: true,
          permissionState: StepPermissionState.granted,
          status: StepTrackingStatus.listening,
          todaySteps: 100,
        ),
      );
      await coordinator.waitForPendingUpdates();
      expect(service.shownPayloads, isEmpty);

      // Disabled.
      tracker.emit(_activeSnapshot(isEnabled: false));
      await coordinator.waitForPendingUpdates();
      expect(service.shownPayloads, isEmpty);

      // Activity-recognition permission denied.
      tracker.emit(
        _activeSnapshot(permissionState: StepPermissionState.denied),
      );
      await coordinator.waitForPendingUpdates();
      expect(service.shownPayloads, isEmpty);

      // Terminal tracking statuses suppress display even when enabled.
      for (final terminalStatus in const <StepTrackingStatus>[
        StepTrackingStatus.unsupported,
        StepTrackingStatus.permissionRequired,
        StepTrackingStatus.permissionPermanentlyDenied,
        StepTrackingStatus.error,
      ]) {
        tracker.emit(_activeSnapshot(status: terminalStatus));
        await coordinator.waitForPendingUpdates();
        expect(service.shownPayloads, isEmpty);
      }

      // All required conditions satisfied -> posts once.
      tracker.emit(_activeSnapshot(todaySteps: 420));
      await coordinator.waitForPendingUpdates();
      expect(service.shownPayloads, hasLength(1));
      expect(
        service.shownPayloads.single.title,
        StepNotificationPayload.defaultTitle,
      );
      expect(service.shownPayloads.single.body, '420 steps · Est. 0.30 km');
      expect(service.shownPayloads.single.stepCount, 420);
      expect(service.requestCalls, 0);
    });

    test('stays visible across inactive, paused, and hidden states without churn and cancels on revocation or terminal status', () async {
      final service = _FakeNotificationService();
      final tracker = _FakeTracker(
        _activeSnapshot(ownerUserId: ownerA, activeDate: today, todaySteps: 95),
      );
      final coordinator = StepNotificationCoordinator(
        tracker: tracker,
        notificationService: service,
      );
      addTearDown(coordinator.dispose);
      addTearDown(tracker.dispose);

      await coordinator.waitForPendingUpdates();
      expect(service.shownPayloads, hasLength(1));
      expect(service.shownPayloads.last.body, '95 steps · Est. 0.07 km');
      expect(service.cancelCalls, 0);

      // Simulate inactive / paused / hidden transitions (background + idle).
      tracker.emit(
        _activeSnapshot(
          ownerUserId: ownerA,
          activeDate: today,
          isForeground: false,
          isListening: true,
          status: StepTrackingStatus.listening,
          todaySteps: 95,
        ),
      );
      tracker.emit(
        _activeSnapshot(
          ownerUserId: ownerA,
          activeDate: today,
          isForeground: false,
          isListening: false,
          status: StepTrackingStatus.idle,
          todaySteps: 95,
        ),
      );
      // Resume with unchanged step count -> zero cancel or repost.
      tracker.emit(
        _activeSnapshot(
          ownerUserId: ownerA,
          activeDate: today,
          isForeground: true,
          isListening: true,
          status: StepTrackingStatus.listening,
          todaySteps: 95,
        ),
      );
      await coordinator.waitForPendingUpdates();
      expect(service.cancelCalls, 0);
      expect(service.shownPayloads, hasLength(1));

      // Fresh step reading updates the notification.
      tracker.emit(
        _activeSnapshot(
          ownerUserId: ownerA,
          activeDate: today,
          todaySteps: 112,
        ),
      );
      await coordinator.waitForPendingUpdates();
      expect(service.shownPayloads, hasLength(2));
      expect(service.shownPayloads.last.body, '112 steps · Est. 0.08 km');
      expect(service.cancelCalls, 0);

      // Activity-recognition permission revocation cancels immediately.
      tracker.emit(
        _activeSnapshot(
          ownerUserId: ownerA,
          activeDate: today,
          permissionState: StepPermissionState.denied,
          todaySteps: 112,
        ),
      );
      await coordinator.waitForPendingUpdates();
      expect(service.cancelCalls, 1);

      // Restore, then verify terminal error status cancels.
      tracker.emit(
        _activeSnapshot(
          ownerUserId: ownerA,
          activeDate: today,
          todaySteps: 112,
        ),
      );
      await coordinator.waitForPendingUpdates();
      expect(service.shownPayloads, hasLength(3));
      tracker.emit(
        _activeSnapshot(
          ownerUserId: ownerA,
          activeDate: today,
          status: StepTrackingStatus.error,
          todaySteps: 112,
        ),
      );
      await coordinator.waitForPendingUpdates();
      expect(service.cancelCalls, 2);

      // Restore, then verify unsupported status cancels.
      tracker.emit(
        _activeSnapshot(
          ownerUserId: ownerA,
          activeDate: today,
          todaySteps: 112,
        ),
      );
      await coordinator.waitForPendingUpdates();
      expect(service.shownPayloads, hasLength(4));
      tracker.emit(
        _activeSnapshot(
          ownerUserId: ownerA,
          activeDate: today,
          status: StepTrackingStatus.unsupported,
          todaySteps: 112,
        ),
      );
      await coordinator.waitForPendingUpdates();
      expect(service.cancelCalls, 3);
    });
  });

  group('StepNotificationCoordinator — content formatting', () {
    test('uses fallback text for null count, keeps zero distinct, and updates on changes', () async {
      final service = _FakeNotificationService();
      final tracker = _FakeTracker(
        _activeSnapshot(ownerUserId: ownerA, todaySteps: null),
      );
      final coordinator = StepNotificationCoordinator(
        tracker: tracker,
        notificationService: service,
      );
      addTearDown(coordinator.dispose);
      addTearDown(tracker.dispose);

      await coordinator.waitForPendingUpdates();
      expect(service.shownPayloads, hasLength(1));
      expect(
        service.shownPayloads.last.body,
        StepNotificationPayload.fallbackBody,
      );
      expect(service.shownPayloads.last.stepCount, isNull);

      // Valid zero is distinct from null.
      tracker.emit(_activeSnapshot(ownerUserId: ownerA, todaySteps: 0));
      await coordinator.waitForPendingUpdates();
      expect(service.shownPayloads, hasLength(2));
      expect(service.shownPayloads.last.body, '0 steps · Est. 0 km · ~0 kcal');
      expect(service.shownPayloads.last.stepCount, 0);

      // Sensor step increase.
      tracker.emit(_activeSnapshot(ownerUserId: ownerA, todaySteps: 1234));
      await coordinator.waitForPendingUpdates();
      expect(service.shownPayloads, hasLength(3));
      expect(service.shownPayloads.last.body, '1,234 steps · Est. 0.89 km');
      expect(service.shownPayloads.last.stepCount, 1234);

      // Manual correction.
      tracker.emit(_activeSnapshot(ownerUserId: ownerA, todaySteps: 5000));
      await coordinator.waitForPendingUpdates();
      expect(service.shownPayloads, hasLength(4));
      expect(service.shownPayloads.last.body, '5,000 steps · Est. 3.60 km');
      expect(service.shownPayloads.last.stepCount, 5000);

      // Manual delete clears count -> fallback, never fabricated 0.
      tracker.emit(_activeSnapshot(ownerUserId: ownerA, todaySteps: null));
      await coordinator.waitForPendingUpdates();
      expect(service.shownPayloads, hasLength(5));
      expect(
        service.shownPayloads.last.body,
        StepNotificationPayload.fallbackBody,
      );
      expect(service.shownPayloads.last.stepCount, isNull);

      // No PII / user ID in notification text.
      for (final payload in service.shownPayloads) {
        expect(payload.title, isNot(contains(ownerA)));
        expect(payload.body, isNot(contains(ownerA)));
      }
    });
  });

  group('StepNotificationCoordinator — permission caching and refresh', () {
    test(
      'caches permission across step updates and never auto-requests',
      () async {
        final service = _FakeNotificationService();
        final tracker = _FakeTracker(
          _activeSnapshot(ownerUserId: ownerA, todaySteps: 100),
        );
        final coordinator = StepNotificationCoordinator(
          tracker: tracker,
          notificationService: service,
        );
        addTearDown(coordinator.dispose);
        addTearDown(tracker.dispose);

        await coordinator.waitForPendingUpdates();
        expect(service.checkCalls, 1);
        expect(service.requestCalls, 0);

        tracker.emit(_activeSnapshot(ownerUserId: ownerA, todaySteps: 150));
        await coordinator.waitForPendingUpdates();
        tracker.emit(_activeSnapshot(ownerUserId: ownerA, todaySteps: 200));
        await coordinator.waitForPendingUpdates();

        expect(service.checkCalls, 1);
        expect(service.shownPayloads, hasLength(3));
        expect(
          service.shownPayloads.map((payload) => payload.body).toList(),
          const <String>[
            '100 steps · Est. 0.07 km',
            '150 steps · Est. 0.11 km',
            '200 steps · Est. 0.14 km',
          ],
        );
        expect(service.requestCalls, 0);
      },
    );

    test('handles denied, permanentlyDenied, and unavailable states and refreshes explicitly', () async {
      final service = _FakeNotificationService(
        initialPermission: const StepNotificationPermissionResult(
          state: StepNotificationPermissionState.denied,
          notificationsEnabled: true,
          runtimePermissionGranted: false,
          canShowNotification: false,
        ),
      );
      final tracker = _FakeTracker(
        _activeSnapshot(ownerUserId: ownerA, todaySteps: 300),
      );
      final coordinator = StepNotificationCoordinator(
        tracker: tracker,
        notificationService: service,
      );
      addTearDown(coordinator.dispose);
      addTearDown(tracker.dispose);

      await coordinator.waitForPendingUpdates();
      expect(service.shownPayloads, isEmpty);
      expect(service.requestCalls, 0);

      // Permanently denied via explicit refresh.
      service.permissionResult = const StepNotificationPermissionResult(
        state: StepNotificationPermissionState.permanentlyDenied,
        notificationsEnabled: true,
        runtimePermissionGranted: false,
        canShowNotification: false,
      );
      final permDenied = await coordinator.refreshPermission();
      expect(
        permDenied.state,
        StepNotificationPermissionState.permanentlyDenied,
      );
      expect(service.shownPayloads, isEmpty);

      // Unavailable via explicit refresh.
      service.permissionResult =
          const StepNotificationPermissionResult.unavailable();
      final unavail = await coordinator.refreshPermission();
      expect(unavail.state, StepNotificationPermissionState.unavailable);
      expect(service.shownPayloads, isEmpty);

      // Granted via explicit refresh -> notification displays immediately.
      service.permissionResult = const StepNotificationPermissionResult(
        state: StepNotificationPermissionState.granted,
        notificationsEnabled: true,
        runtimePermissionGranted: true,
        canShowNotification: true,
      );
      final granted = await coordinator.refreshPermission();
      expect(granted.canShowNotification, isTrue);
      expect(service.shownPayloads, hasLength(1));
      expect(service.shownPayloads.single.body, '300 steps · Est. 0.22 km');

      // Revoked via explicit refresh -> active notification is cancelled.
      service.permissionResult = const StepNotificationPermissionResult(
        state: StepNotificationPermissionState.denied,
        notificationsEnabled: false,
        runtimePermissionGranted: false,
        canShowNotification: false,
      );
      await coordinator.refreshPermission();
      expect(service.cancelCalls, 1);
      expect(service.requestCalls, 0);
    });

    test('coalesces overlapping refreshPermission calls and swallows service errors', () async {
      final completer = Completer<StepNotificationPermissionResult>();
      final service = _FakeNotificationService()
        ..onCheckPermission = () => completer.future;
      final tracker = _FakeTracker(
        _activeSnapshot(ownerUserId: ownerA, todaySteps: 100),
      );
      final coordinator = StepNotificationCoordinator(
        tracker: tracker,
        notificationService: service,
      );
      addTearDown(coordinator.dispose);
      addTearDown(tracker.dispose);

      // Kick off overlapping refreshes while initial check is in flight.
      final refresh1 = coordinator.refreshPermission();
      final refresh2 = coordinator.refreshPermission();
      expect(identical(refresh1, refresh2), isTrue);

      completer.complete(
        const StepNotificationPermissionResult(
          state: StepNotificationPermissionState.granted,
          notificationsEnabled: true,
          runtimePermissionGranted: true,
          canShowNotification: true,
        ),
      );
      final refreshed = await refresh1;
      expect(refreshed.canShowNotification, isTrue);
      // 1 initial check + 1 coalesced refresh.
      expect(service.checkCalls, 2);

      service.throwOnShow = true;
      tracker.emit(_activeSnapshot(ownerUserId: ownerA, todaySteps: 999));
      await expectLater(coordinator.waitForPendingUpdates(), completes);
    });
  });

  group('StepNotificationCoordinator — account isolation & async ordering', () {
    test(
      'A -> null cancels immediately and clears cached render state',
      () async {
        final service = _FakeNotificationService();
        final tracker = _FakeTracker(
          _activeSnapshot(ownerUserId: ownerA, todaySteps: 600),
        );
        final coordinator = StepNotificationCoordinator(
          tracker: tracker,
          notificationService: service,
        );
        addTearDown(coordinator.dispose);
        addTearDown(tracker.dispose);

        await coordinator.waitForPendingUpdates();
        expect(service.shownPayloads, hasLength(1));

        tracker.emit(const AutomaticStepTrackingSnapshot(initialized: true));
        await coordinator.waitForPendingUpdates();
        expect(service.cancelCalls, 1);

        // Repeated signed-out snapshots do not cancel repeatedly.
        tracker.emit(const AutomaticStepTrackingSnapshot(initialized: true));
        await coordinator.waitForPendingUpdates();
        expect(service.cancelCalls, 1);
      },
    );

    test('A -> B cancels A before evaluating/rendering B and suppresses A count while B loads', () async {
      final service = _FakeNotificationService();
      final tracker = _FakeTracker(
        _activeSnapshot(ownerUserId: ownerA, todaySteps: 1200),
      );
      final coordinator = StepNotificationCoordinator(
        tracker: tracker,
        notificationService: service,
      );
      addTearDown(coordinator.dispose);
      addTearDown(tracker.dispose);

      await coordinator.waitForPendingUpdates();
      service.events.clear();

      // Switch to B while B is still loading / uninitialized.
      tracker.emit(
        _activeSnapshot(
          ownerUserId: ownerB,
          initialized: false,
          todaySteps: null,
        ),
      );
      await coordinator.waitForPendingUpdates();
      expect(service.events, const <String>['cancel']);

      // B finishes initializing with its own count.
      tracker.emit(
        _activeSnapshot(ownerUserId: ownerB, initialized: true, todaySteps: 45),
      );
      await coordinator.waitForPendingUpdates();
      expect(service.events, const <String>[
        'cancel',
        'show:45 steps · Est. 0.03 km',
      ]);

      // Direct switch B -> A cancels before rendering A.
      service.events.clear();
      tracker.emit(
        _activeSnapshot(
          ownerUserId: ownerA,
          initialized: true,
          todaySteps: 1300,
        ),
      );
      await coordinator.waitForPendingUpdates();
      expect(service.events, const <String>[
        'cancel',
        'show:1,300 steps · Est. 0.94 km',
      ]);
    });

    test(
      'stale permission check started for A cannot post after switching to B',
      () async {
        final checkCompleterA = Completer<StepNotificationPermissionResult>();
        var checkCount = 0;
        final service = _FakeNotificationService()
          ..onCheckPermission = () {
            checkCount++;
            if (checkCount == 1) return checkCompleterA.future;
            return Future<StepNotificationPermissionResult>.value(
              const StepNotificationPermissionResult(
                state: StepNotificationPermissionState.granted,
                notificationsEnabled: true,
                runtimePermissionGranted: true,
                canShowNotification: true,
              ),
            );
          };

        final tracker = _FakeTracker(
          _activeSnapshot(ownerUserId: ownerA, todaySteps: 777),
        );
        final coordinator = StepNotificationCoordinator(
          tracker: tracker,
          notificationService: service,
        );
        addTearDown(coordinator.dispose);
        addTearDown(tracker.dispose);

        // Let A's permission check start and block on checkCompleterA.
        await Future<void>.delayed(Duration.zero);
        expect(checkCount, 1);

        // Switch to B before A's check completes.
        tracker.emit(_activeSnapshot(ownerUserId: ownerB, todaySteps: 12));

        checkCompleterA.complete(
          const StepNotificationPermissionResult(
            state: StepNotificationPermissionState.granted,
            notificationsEnabled: true,
            runtimePermissionGranted: true,
            canShowNotification: true,
          ),
        );
        await coordinator.waitForPendingUpdates();

        // A's stale check is discarded and B performs its own check before posting.
        expect(checkCount, 2);
        expect(service.shownPayloads, hasLength(1));
        expect(service.shownPayloads.single.body, '12 steps · Est. 0.01 km');
        expect(service.shownPayloads.single.stepCount, 12);
      },
    );

    test('delayed showOrUpdate for old count is cancelled and replaced cleanly on owner switch', () async {
      final showACompleter = Completer<StepNotificationUpdateResult>();
      var showCount = 0;
      final service = _FakeNotificationService()
        ..onShowOrUpdate = (payload) {
          showCount++;
          if (showCount == 1) return showACompleter.future;
          return Future<StepNotificationUpdateResult>.value(
            const StepNotificationUpdateResult(
              shown: true,
              deduplicated: false,
              notificationsEnabled: true,
              permissionState: StepNotificationPermissionState.granted,
            ),
          );
        };

      final tracker = _FakeTracker(
        _activeSnapshot(ownerUserId: ownerA, todaySteps: 999),
      );
      final coordinator = StepNotificationCoordinator(
        tracker: tracker,
        notificationService: service,
      );
      addTearDown(coordinator.dispose);
      addTearDown(tracker.dispose);

      await Future<void>.delayed(Duration.zero);
      expect(service.events, const <String>[
        'check',
        'show:999 steps · Est. 0.72 km',
      ]);

      // Switch to B while A's showOrUpdate is still in flight.
      tracker.emit(_activeSnapshot(ownerUserId: ownerB, todaySteps: 10));

      showACompleter.complete(
        const StepNotificationUpdateResult(
          shown: true,
          deduplicated: false,
          notificationsEnabled: true,
          permissionState: StepNotificationPermissionState.granted,
        ),
      );
      await coordinator.waitForPendingUpdates();

      expect(service.events, const <String>[
        'check',
        'show:999 steps · Est. 0.72 km',
        'cancel',
        'show:10 steps · Est. 0.01 km',
      ]);
    });
  });

  group('StepNotificationCoordinator — deduplication and disposal', () {
    test('deduplicates identical active and inactive snapshots', () async {
      final service = _FakeNotificationService();
      final tracker = _FakeTracker(
        _activeSnapshot(ownerUserId: ownerA, activeDate: today, todaySteps: 50),
      );
      final coordinator = StepNotificationCoordinator(
        tracker: tracker,
        notificationService: service,
      );
      addTearDown(coordinator.dispose);
      addTearDown(tracker.dispose);

      await coordinator.waitForPendingUpdates();
      expect(service.shownPayloads, hasLength(1));

      // Identical active snapshots produce zero extra showOrUpdate calls.
      tracker.emit(
        _activeSnapshot(ownerUserId: ownerA, activeDate: today, todaySteps: 50),
      );
      tracker.emit(
        _activeSnapshot(ownerUserId: ownerA, activeDate: today, todaySteps: 50),
      );
      await coordinator.waitForPendingUpdates();
      expect(service.shownPayloads, hasLength(1));

      // Transient background/idle snapshots keep the notification posted without churn.
      tracker.emit(
        _activeSnapshot(
          ownerUserId: ownerA,
          activeDate: today,
          isForeground: false,
          todaySteps: 50,
        ),
      );
      tracker.emit(
        _activeSnapshot(
          ownerUserId: ownerA,
          activeDate: today,
          isForeground: false,
          isListening: false,
          status: StepTrackingStatus.idle,
          todaySteps: 50,
        ),
      );
      await coordinator.waitForPendingUpdates();
      expect(service.shownPayloads, hasLength(1));
      expect(service.cancelCalls, 0);

      // Disable once -> cancels once; repeated disabled snapshots do not re-cancel.
      tracker.emit(_activeSnapshot(ownerUserId: ownerA, isEnabled: false));
      tracker.emit(_activeSnapshot(ownerUserId: ownerA, isEnabled: false));
      tracker.emit(
        _activeSnapshot(
          ownerUserId: ownerA,
          isEnabled: false,
          isListening: false,
        ),
      );
      await coordinator.waitForPendingUpdates();
      expect(service.cancelCalls, 1);
    });

    test(
      'dispose removes tracker listener and prevents subsequent operations',
      () async {
        final service = _FakeNotificationService();
        final tracker = _FakeTracker(
          _activeSnapshot(ownerUserId: ownerA, todaySteps: 200),
        );
        final coordinator = StepNotificationCoordinator(
          tracker: tracker,
          notificationService: service,
        );
        addTearDown(tracker.dispose);

        await coordinator.waitForPendingUpdates();
        expect(tracker.listenerCount, 1);
        expect(service.shownPayloads, hasLength(1));

        coordinator.dispose();
        await coordinator.waitForPendingUpdates();
        expect(coordinator.isDisposed, isTrue);
        expect(tracker.listenerCount, 0);

        final checksAfterDispose = service.checkCalls;
        final showsAfterDispose = service.shownPayloads.length;
        final cancelsAfterDispose = service.cancelCalls;

        tracker.emit(_activeSnapshot(ownerUserId: ownerA, todaySteps: 999));
        final refreshed = await coordinator.refreshPermission();
        await coordinator.waitForPendingUpdates();

        expect(refreshed, const StepNotificationPermissionResult.unavailable());
        expect(service.checkCalls, checksAfterDispose);
        expect(service.shownPayloads.length, showsAfterDispose);
        expect(service.cancelCalls, cancelsAfterDispose);
      },
    );

    test('dispose during in-flight showOrUpdate cancels only after it settles and never duplicates', () async {
      final showCompleter = Completer<StepNotificationUpdateResult>();
      final service = _FakeNotificationService();
      service.onShowOrUpdate = (_) async {
        final result = await showCompleter.future;
        service.events.add('show-done');
        return result;
      };
      final tracker = _FakeTracker(
        _activeSnapshot(ownerUserId: ownerA, todaySteps: 100),
      );
      final coordinator = StepNotificationCoordinator(
        tracker: tracker,
        notificationService: service,
      );
      addTearDown(tracker.dispose);

      await Future<void>.delayed(Duration.zero);
      expect(service.events, const <String>[
        'check',
        'show:100 steps · Est. 0.07 km',
      ]);
      expect(tracker.listenerCount, 1);

      // Dispose synchronously while showOrUpdate is still in flight.
      coordinator.dispose();
      expect(coordinator.isDisposed, isTrue);
      expect(tracker.listenerCount, 0);
      expect(service.cancelCalls, 0);

      // Post-disposal events and API calls must not schedule any new work.
      tracker.emit(_activeSnapshot(ownerUserId: ownerA, todaySteps: 250));
      final refreshed = await coordinator.refreshPermission();
      final requested = await coordinator.requestPermission();
      expect(refreshed, const StepNotificationPermissionResult.unavailable());
      expect(requested, const StepNotificationPermissionResult.unavailable());

      // Cancellation remains queued until the in-flight showOrUpdate settles.
      await Future<void>.delayed(Duration.zero);
      expect(service.cancelCalls, 0);

      showCompleter.complete(
        const StepNotificationUpdateResult(
          shown: true,
          deduplicated: false,
          notificationsEnabled: true,
          permissionState: StepNotificationPermissionState.granted,
        ),
      );
      await coordinator.waitForPendingUpdates();

      expect(service.events, const <String>[
        'check',
        'show:100 steps · Est. 0.07 km',
        'show-done',
        'cancel',
      ]);
      expect(service.shownPayloads, hasLength(1));
      expect(service.checkCalls, 1);
      expect(service.requestCalls, 0);
      expect(service.cancelCalls, 1);

      // Repeated disposal does not issue a duplicate cancellation.
      coordinator.dispose();
      await coordinator.waitForPendingUpdates();
      expect(service.cancelCalls, 1);
    });

    test('dispose suppresses queued snapshot updates behind in-flight showOrUpdate and swallows cancel errors', () async {
      final showCompleter = Completer<StepNotificationUpdateResult>();
      final service = _FakeNotificationService()..throwOnCancel = true;
      service.onShowOrUpdate = (_) => showCompleter.future;
      final tracker = _FakeTracker(
        _activeSnapshot(ownerUserId: ownerA, todaySteps: 100),
      );
      final coordinator = StepNotificationCoordinator(
        tracker: tracker,
        notificationService: service,
      );
      addTearDown(tracker.dispose);

      await Future<void>.delayed(Duration.zero);
      expect(service.events, const <String>[
        'check',
        'show:100 steps · Est. 0.07 km',
      ]);

      // Queue another update behind the in-flight showOrUpdate, then dispose.
      tracker.emit(_activeSnapshot(ownerUserId: ownerA, todaySteps: 200));
      coordinator.dispose();
      expect(coordinator.isDisposed, isTrue);
      expect(tracker.listenerCount, 0);
      expect(service.cancelCalls, 0);

      showCompleter.complete(
        const StepNotificationUpdateResult(
          shown: true,
          deduplicated: false,
          notificationsEnabled: true,
          permissionState: StepNotificationPermissionState.granted,
        ),
      );
      await expectLater(coordinator.waitForPendingUpdates(), completes);

      expect(service.events, const <String>[
        'check',
        'show:100 steps · Est. 0.07 km',
        'cancel',
      ]);
      expect(service.shownPayloads, hasLength(1));
      expect(service.cancelCalls, 1);

      // Repeated disposal and tracker emissions remain no-ops.
      coordinator.dispose();
      tracker.emit(_activeSnapshot(ownerUserId: ownerA, todaySteps: 300));
      await coordinator.waitForPendingUpdates();
      expect(service.shownPayloads, hasLength(1));
      expect(service.cancelCalls, 1);
    });
  });
}
