import 'dart:async';

import 'package:flutter/foundation.dart';

import '../domain/daily_steps_values.dart';
import '../domain/step_notification_service.dart';
import '../domain/step_tracking_models.dart';
import 'automatic_step_tracker_controller.dart';
import 'step_notification_content.dart';

/// Coordinates FitTrack's single persistent Android step-count notification
/// by observing [AutomaticStepTrackerController] snapshots.
///
/// Strictly decoupled from Point 3's sensor engine, accumulator, checkpoint
/// store, and sync coordinator. Never requests OS notification permission
/// automatically, never fabricates a zero step count, never includes account
/// identifiers or personal data in notification content, and enforces strict
/// owner isolation across sign-out and account transitions.
class StepNotificationCoordinator extends ChangeNotifier {
  StepNotificationCoordinator({
    required this._tracker,
    required this._notificationService,
    this._metricsController,
  }) {
    _tracker.addListener(_handleTrackerChanged);
    _metricsController?.addListener(_handleMetricsChanged);
    _handleTrackerChanged();
  }

  final AutomaticStepTrackerController _tracker;
  final StepNotificationService _notificationService;
  final StepNotificationMetricsController? _metricsController;

  Future<void> _operationQueue = Future<void>.value();
  Future<StepNotificationPermissionResult>? _inFlightPermissionRefresh;
  Future<StepNotificationPermissionResult>? _inFlightPermissionRequest;

  int _operationGeneration = 0;
  String? _lastOwnerUserId;
  _RenderedNotificationKey? _activeRenderedKey;
  StepNotificationPermissionResult? _cachedPermission;
  bool _isRequestingPermission = false;
  bool _mayHaveDisplayedNotification = false;
  bool _pendingOwnerCancel = false;
  bool _disposed = false;

  /// Whether [dispose] has been called on this coordinator.
  bool get isDisposed => _disposed;

  /// Whether an explicit user-triggered permission request is currently active.
  bool get isRequestingPermission => _isRequestingPermission;

  /// Most recently observed OS notification permission result, if any.
  StepNotificationPermissionResult? get cachedPermission => _cachedPermission;

  /// Evaluates whether [snapshot] satisfies every requirement to display the
  /// persistent step-tracking notification.
  ///
  /// Intentionally decoupled from transient foreground and sensor-listening
  /// states (`isForeground`, `isListening`, `StepTrackingStatus.idle`) so the
  /// notification remains visible when opening the notification shade or
  /// temporarily leaving FitTrack, while suppressing display when tracking is
  /// disabled, permission is unavailable, or tracking enters a terminal
  /// unsupported, permission, or error state.
  static bool isSnapshotActive(AutomaticStepTrackingSnapshot snapshot) {
    final normalizedOwner = _normalizeOwner(snapshot.ownerUserId);
    return snapshot.initialized &&
        normalizedOwner != null &&
        snapshot.activeDate != null &&
        snapshot.isEnabled &&
        snapshot.permissionState.isAllowed &&
        (snapshot.status == StepTrackingStatus.listening ||
            snapshot.status == StepTrackingStatus.idle);
  }

  /// Builds a privacy-safe [StepNotificationPayload] for [snapshot].
  ///
  /// Uses [StepNotificationPayload.fallbackBody] when `todaySteps` is `null`
  /// (or defensively negative) so zero is never fabricated. Contains no user
  /// IDs, emails, or account identifiers.
  static StepNotificationPayload buildPayload(
    AutomaticStepTrackingSnapshot snapshot, {
    StepNotificationMetricsContext? metrics,
  }) => buildStepNotificationPayload(snapshot, metrics: metrics);

  /// Explicitly re-checks OS notification permission (for example on app
  /// resume) and reconciles the active notification against the current
  /// tracker snapshot.
  ///
  /// Concurrent calls coalesce into a single in-flight platform request.
  /// Never triggers a runtime permission prompt.
  Future<StepNotificationPermissionResult> refreshPermission() {
    if (_disposed) {
      return Future<StepNotificationPermissionResult>.value(
        const StepNotificationPermissionResult.unavailable(),
      );
    }
    final existing = _inFlightPermissionRefresh;
    if (existing != null) return existing;

    final completer = Completer<StepNotificationPermissionResult>();
    final future = completer.future;
    _inFlightPermissionRefresh = future;

    _enqueue(() async {
      try {
        if (_disposed) {
          completer.complete(
            const StepNotificationPermissionResult.unavailable(),
          );
          return;
        }
        final generation = _operationGeneration;
        final ownerAtStart = _lastOwnerUserId;
        final result = await _safeCheckPermission();
        if (_disposed) {
          completer.complete(
            const StepNotificationPermissionResult.unavailable(),
          );
          return;
        }
        // OS notification permission is app-wide; retain it across same-owner
        // snapshot updates (such as resume completing while checking) so no
        // duplicate checkPermission call is needed.
        if (ownerAtStart == _lastOwnerUserId) {
          _setCachedPermission(result);
        }
        if (generation == _operationGeneration) {
          await _applySnapshotForGeneration(generation);
        }
        completer.complete(result);
      } finally {
        if (identical(_inFlightPermissionRefresh, future)) {
          _inFlightPermissionRefresh = null;
        }
      }
    });

    return future;
  }

  /// Requests OS notification permission **only** in response to an explicit
  /// user action, then updates cached state and reconciles the active
  /// notification against the current tracker snapshot.
  ///
  /// Concurrent calls coalesce so a double tap cannot trigger overlapping
  /// platform permission dialogs.
  Future<StepNotificationPermissionResult> requestPermission() {
    if (_disposed) {
      return Future<StepNotificationPermissionResult>.value(
        const StepNotificationPermissionResult.unavailable(),
      );
    }
    final existing = _inFlightPermissionRequest;
    if (existing != null) return existing;

    final completer = Completer<StepNotificationPermissionResult>();
    final future = completer.future;
    _inFlightPermissionRequest = future;
    _setRequestingPermission(true);

    _enqueue(() async {
      try {
        if (_disposed) {
          completer.complete(
            const StepNotificationPermissionResult.unavailable(),
          );
          return;
        }
        final generation = _operationGeneration;
        final ownerAtStart = _lastOwnerUserId;
        final result = await _safeRequestPermission();
        if (_disposed) {
          completer.complete(
            const StepNotificationPermissionResult.unavailable(),
          );
          return;
        }
        if (ownerAtStart == _lastOwnerUserId) {
          _setCachedPermission(result);
        }
        if (generation == _operationGeneration) {
          await _applySnapshotForGeneration(generation);
        }
        completer.complete(result);
      } finally {
        if (identical(_inFlightPermissionRequest, future)) {
          _inFlightPermissionRequest = null;
        }
        _setRequestingPermission(false);
      }
    });

    return future;
  }

  /// Refreshes owner-scoped height, weight, and measurement-unit metrics and
  /// updates the active notification if formatted content changed.
  Future<void> refreshMetrics() async {
    if (_disposed) return;
    final controller = _metricsController;
    if (controller == null) return;
    await controller.refreshForOwner(
      _tracker.snapshot.ownerUserId,
      force: true,
    );
  }

  /// Waits until all currently queued notification operations finish.
  @visibleForTesting
  Future<void> waitForPendingUpdates() async {
    Future<void>? current;
    while (!identical(current, _operationQueue)) {
      current = _operationQueue;
      await current;
    }
  }

  /// Removes the tracker listener, queues cancellation of any previously
  /// displayed notification behind in-flight operations, and prevents any
  /// subsequent operations.
  @override
  void dispose() {
    if (_disposed) return;
    final keepForBackgroundService =
        _tracker.snapshot.isBackgroundTrackingActive;
    _disposed = true;
    _operationGeneration++;
    _tracker.removeListener(_handleTrackerChanged);
    _metricsController?.removeListener(_handleMetricsChanged);
    _activeRenderedKey = null;
    _lastOwnerUserId = null;
    _cachedPermission = null;
    _isRequestingPermission = false;
    _pendingOwnerCancel = false;
    if (_mayHaveDisplayedNotification && !keepForBackgroundService) {
      _mayHaveDisplayedNotification = false;
      _enqueue(() async {
        await _safeCancel();
      });
    } else {
      _mayHaveDisplayedNotification = false;
    }
    super.dispose();
  }

  void _handleMetricsChanged() {
    _handleTrackerChanged();
  }

  void _handleTrackerChanged() {
    if (_disposed) return;

    final snapshot = _tracker.snapshot;
    final nextOwner = _normalizeOwner(snapshot.ownerUserId);
    final ownerChanged = nextOwner != _lastOwnerUserId;

    if (ownerChanged) {
      final hadPreviousOwnerOrDisplay =
          _lastOwnerUserId != null ||
          _activeRenderedKey != null ||
          _mayHaveDisplayedNotification;
      _lastOwnerUserId = nextOwner;
      _activeRenderedKey = null;
      _operationGeneration++;
      if (hadPreviousOwnerOrDisplay) {
        _pendingOwnerCancel = true;
      }
      final generation = _operationGeneration;
      _enqueue(() => _applySnapshotForGeneration(generation));
      return;
    }

    if (!isSnapshotActive(snapshot)) {
      if (_activeRenderedKey == null &&
          !_mayHaveDisplayedNotification &&
          !_pendingOwnerCancel) {
        return;
      }
      _operationGeneration++;
      final generation = _operationGeneration;
      _enqueue(() => _applySnapshotForGeneration(generation));
      return;
    }

    final candidateKey = _buildRenderKey(
      normalizedOwner: nextOwner!,
      snapshot: snapshot,
      payload: buildPayload(snapshot, metrics: _metricsFor(snapshot)),
    );
    if (_activeRenderedKey == candidateKey && !_pendingOwnerCancel) {
      return;
    }

    _operationGeneration++;
    final generation = _operationGeneration;
    _enqueue(() => _applySnapshotForGeneration(generation));
  }

  void _enqueue(Future<void> Function() task) {
    _operationQueue = _operationQueue.then((_) => task()).catchError((_) {
      // Notification coordination errors must never crash tracking or UI.
    });
  }

  Future<void> _applySnapshotForGeneration(int generation) async {
    if (_disposed || generation != _operationGeneration) return;

    if (_pendingOwnerCancel) {
      await _cancelAndResetRenderState();
      if (_disposed || generation != _operationGeneration) return;
    }

    final snapshot = _tracker.snapshot;
    final owner = _normalizeOwner(snapshot.ownerUserId);
    if (owner == null || !isSnapshotActive(snapshot)) {
      if (owner != null &&
          snapshot.isBackgroundTrackingActive &&
          !_pendingOwnerCancel) {
        return;
      }
      if (_activeRenderedKey != null || _mayHaveDisplayedNotification) {
        await _cancelAndResetRenderState();
      }
      return;
    }

    var permission = _cachedPermission;
    if (permission == null) {
      permission = await _safeCheckPermission();
      if (_disposed || generation != _operationGeneration) return;
      _setCachedPermission(permission);
    }

    if (!permission.canShowNotification) {
      if (_activeRenderedKey != null || _mayHaveDisplayedNotification) {
        await _cancelAndResetRenderState();
      }
      return;
    }

    final payload = buildPayload(snapshot, metrics: _metricsFor(snapshot));
    final desiredKey = _buildRenderKey(
      normalizedOwner: owner,
      snapshot: snapshot,
      payload: payload,
    );
    if (_activeRenderedKey == desiredKey) {
      return;
    }

    // Mark prior to crossing the async boundary so any subsequent owner switch
    // or sign-out is guaranteed to cancel after this in-flight call settles.
    _mayHaveDisplayedNotification = true;
    final updateResult = await _safeShowOrUpdate(payload);
    if (_disposed || generation != _operationGeneration) return;

    if (updateResult.permissionState ==
        StepNotificationPermissionState.unavailable) {
      _activeRenderedKey = null;
      _setCachedPermission(
        const StepNotificationPermissionResult.unavailable(),
      );
      return;
    }

    if (!updateResult.permissionState.canDisplay ||
        !updateResult.notificationsEnabled) {
      _setCachedPermission(
        StepNotificationPermissionResult(
          state: updateResult.permissionState.canDisplay
              ? StepNotificationPermissionState.denied
              : updateResult.permissionState,
          notificationsEnabled: updateResult.notificationsEnabled,
          runtimePermissionGranted: updateResult.permissionState.canDisplay,
          canShowNotification: false,
        ),
      );
      await _cancelAndResetRenderState();
      return;
    }

    if (updateResult.shown || updateResult.deduplicated) {
      _activeRenderedKey = desiredKey;
    } else {
      _activeRenderedKey = null;
    }
  }

  Future<void> _cancelAndResetRenderState() async {
    final shouldCancel =
        _pendingOwnerCancel ||
        _activeRenderedKey != null ||
        _mayHaveDisplayedNotification;
    _pendingOwnerCancel = false;
    _activeRenderedKey = null;
    if (!shouldCancel) return;
    _mayHaveDisplayedNotification = false;
    await _safeCancel();
  }

  void _setCachedPermission(StepNotificationPermissionResult next) {
    if (_disposed || _cachedPermission == next) return;
    _cachedPermission = next;
    notifyListeners();
  }

  void _setRequestingPermission(bool requesting) {
    if (_disposed || _isRequestingPermission == requesting) return;
    _isRequestingPermission = requesting;
    notifyListeners();
  }

  Future<StepNotificationPermissionResult> _safeCheckPermission() async {
    try {
      return await _notificationService.checkPermission();
    } catch (_) {
      return const StepNotificationPermissionResult.unavailable();
    }
  }

  Future<StepNotificationPermissionResult> _safeRequestPermission() async {
    try {
      return await _notificationService.requestPermission();
    } catch (_) {
      return const StepNotificationPermissionResult.unavailable();
    }
  }

  Future<StepNotificationUpdateResult> _safeShowOrUpdate(
    StepNotificationPayload payload,
  ) async {
    try {
      return await _notificationService.showOrUpdate(payload);
    } catch (_) {
      return const StepNotificationUpdateResult.unavailable();
    }
  }

  Future<bool> _safeCancel() async {
    try {
      return await _notificationService.cancel();
    } catch (_) {
      return false;
    }
  }

  static _RenderedNotificationKey _buildRenderKey({
    required String normalizedOwner,
    required AutomaticStepTrackingSnapshot snapshot,
    required StepNotificationPayload payload,
  }) => _RenderedNotificationKey(
    ownerUserId: normalizedOwner,
    activeDateKey: formatStepsDate(snapshot.activeDate!),
    title: payload.title,
    body: payload.body,
    displaySnapshot: payload.displaySnapshot,
    isActive: true,
  );

  StepNotificationMetricsContext? _metricsFor(
    AutomaticStepTrackingSnapshot snapshot,
  ) => _metricsController?.metricsForOwner(snapshot.ownerUserId);

  static String? _normalizeOwner(String? ownerUserId) =>
      normalizeStepNotificationOwner(ownerUserId);
}

@immutable
final class _RenderedNotificationKey {
  const _RenderedNotificationKey({
    required this.ownerUserId,
    required this.activeDateKey,
    required this.title,
    required this.body,
    required this.displaySnapshot,
    required this.isActive,
  });

  /// Kept strictly internal for owner isolation and deduplication.
  final String ownerUserId;

  /// Kept strictly internal for day-rollover deduplication.
  final String activeDateKey;
  final String title;
  final String body;
  final StepNotificationDisplaySnapshot? displaySnapshot;
  final bool isActive;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _RenderedNotificationKey &&
          other.ownerUserId == ownerUserId &&
          other.activeDateKey == activeDateKey &&
          other.title == title &&
          other.body == body &&
          other.displaySnapshot == displaySnapshot &&
          other.isActive == isActive;

  @override
  int get hashCode => Object.hash(
    ownerUserId,
    activeDateKey,
    title,
    body,
    displaySnapshot,
    isActive,
  );
}
