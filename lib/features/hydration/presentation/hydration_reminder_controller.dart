import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../auth/domain/auth_session.dart';
import '../../auth/domain/auth_session_controller.dart';
import '../data/method_channel_hydration_reminder_service.dart';
import '../domain/hydration_goal.dart';
import '../domain/hydration_reminder_repository.dart';
import '../domain/hydration_reminder_settings.dart';
import '../domain/hydration_repository.dart';
import '../domain/hydration_values.dart';

enum HydrationReminderControllerStatus {
  initial,
  loading,
  ready,
  unavailable,
  error,
}

/// Lifecycle-aware coordinator managing Smart Hydration Reminder state,
/// native scheduling synchronization, owner/session isolation, and real-time
/// daily hydration progress/goal updates.
class HydrationReminderController extends ChangeNotifier {
  HydrationReminderController({
    required this._reminderRepository,
    this._entryRepository,
    this._goalRepository,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final HydrationReminderRepository _reminderRepository;
  final HydrationEntryRepository? _entryRepository;
  final HydrationGoalRepository? _goalRepository;
  final DateTime Function() _now;

  HydrationReminderControllerStatus _status =
      HydrationReminderControllerStatus.initial;
  String? _activeOwnerUserId;
  HydrationReminderSettings _settings =
      const HydrationReminderSettings.defaults();
  HydrationDailySnapshot? _hydrationSnapshot;
  HydrationNotificationPermissionSnapshot _permission =
      const HydrationNotificationPermissionSnapshot.unavailable();
  HydrationReminderSchedulingState? _schedulingState;
  HydrationReminderFailureKind? _lastErrorKind;
  HydrationReminderValidationError? _lastValidationError;
  String? _errorMessage;
  int? _lastKnownTargetMl;
  String? _syncedDateKey;

  bool _isSaving = false;
  bool _isSyncingProgress = false;
  bool _isRequestingPermission = false;
  bool _hasSettledSignedOut = false;
  bool _disposed = false;
  bool _isDestinationListenerActive = false;
  String? _pendingDestination;
  int _openHydrationPageCount = 0;

  int _ownerGeneration = 0;
  Future<void>? _operationQueue;
  Future<void>? _inFlightOwnerSync;
  String? _inFlightOwnerTarget;
  bool _hasInFlightOwnerTarget = false;
  Future<void>? _inFlightResumeRefresh;
  String? _inFlightResumeKey;
  Future<HydrationReminderResult<HydrationNotificationPermissionSnapshot>>?
  _inFlightPermissionRequest;

  AuthSessionController? _authController;

  HydrationReminderControllerStatus get status => _status;
  String? get activeOwnerUserId => _activeOwnerUserId;
  HydrationReminderSettings get settings => _settings;
  HydrationDailySnapshot? get hydrationSnapshot => _hydrationSnapshot;
  HydrationNotificationPermissionSnapshot get permission => _permission;
  HydrationReminderSchedulingState? get schedulingState => _schedulingState;
  HydrationScheduleSyncStatus? get scheduleStatus =>
      _schedulingState?.scheduleStatus;
  HydrationPlanStatus? get planStatus => _schedulingState?.planStatus;
  HydrationPlanReason? get planReason => _schedulingState?.planReason;
  int? get nextTriggerEpochMs => _schedulingState?.nextTriggerEpochMs;
  int? get nextPlannedTriggerEpochMs =>
      _schedulingState?.nextPlannedTriggerEpochMs;
  bool? get hasPendingAlarm => _schedulingState?.hasPendingAlarm;
  int? get lastAttemptedSlotEpochMs =>
      _schedulingState?.lastAttemptedSlotEpochMs;
  HydrationDeliveryOutcome? get lastDeliveryOutcome =>
      _schedulingState?.lastDeliveryOutcome;
  int? get lastAlarmReceivedEpochMs =>
      _schedulingState?.lastAlarmReceivedEpochMs;
  int? get lastAlarmPlannedEpochMs => _schedulingState?.lastAlarmPlannedEpochMs;
  int? get lastNotificationPostedEpochMs =>
      _schedulingState?.lastNotificationPostedEpochMs;
  HydrationDiagnosticErrorCategory? get lastErrorCategory =>
      _schedulingState?.lastErrorCategory;
  int? get lastDeliveryAttemptEpochMs =>
      _schedulingState?.lastDeliveryAttemptEpochMs;
  HydrationDeliveryOutcome? get lastScheduleOutcome =>
      _schedulingState?.lastScheduleOutcome;
  HydrationDiagnosticErrorCategory? get lastScheduleErrorCategory =>
      _schedulingState?.lastScheduleErrorCategory;
  int? get lastScheduleUpdatedEpochMs =>
      _schedulingState?.lastScheduleUpdatedEpochMs;
  List<HydrationDeliveryEvent> get deliveryEventHistory =>
      _schedulingState?.deliveryEventHistory ??
      const <HydrationDeliveryEvent>[];
  HydrationChannelState? get channelState => _permission.channelState;
  HydrationChannelState get effectiveChannelState =>
      _permission.effectiveChannelState;
  bool get notificationManagerAvailable =>
      _permission.notificationManagerAvailable;
  HydrationTriggerKind? get nextTriggerKind =>
      _schedulingState?.nextTriggerKind;
  bool get isInsideActiveWindow =>
      _schedulingState?.isInsideActiveWindow ?? false;
  bool get isDailyGoalPaused => _schedulingState?.isDailyGoalPaused ?? false;
  HydrationReminderFailureKind? get lastErrorKind => _lastErrorKind;
  HydrationReminderValidationError? get lastValidationError =>
      _lastValidationError;
  String? get errorMessage => _errorMessage;
  String? get syncedDateKey => _syncedDateKey;

  bool get isSaving => _isSaving;
  bool get isSyncingProgress => _isSyncingProgress;
  bool get isRequestingPermission => _isRequestingPermission;
  bool get isBusy =>
      _status == HydrationReminderControllerStatus.loading ||
      _isSaving ||
      _isSyncingProgress ||
      _isRequestingPermission;
  String? get pendingDestination => _pendingDestination;
  bool get isHydrationPageOpen => _openHydrationPageCount > 0;
  bool get isDisposed => _disposed;

  /// Binds this controller to [authController] so owner switches and sign-out
  /// automatically isolate transient state and activate/clear the native store.
  void bindAuthController(AuthSessionController authController) {
    if (_disposed) return;
    if (identical(_authController, authController)) return;
    _authController?.removeListener(_handleAuthSessionChanged);
    _authController = authController;
    authController.addListener(_handleAuthSessionChanged);
    _handleAuthSessionChanged();
  }

  void _handleAuthSessionChanged() {
    final auth = _authController;
    if (_disposed || auth == null) return;
    if (auth.status == AuthSessionStatus.initializing) {
      // Wait for session restoration before modifying native active owner.
      return;
    }
    if (auth.status == AuthSessionStatus.unavailable) {
      // Temporary auth restoration or stream errors must not clear the active
      // owner or cancel locally scheduled reminders. Explicit sign-out and
      // confirmed owner switches still update native state immediately.
      return;
    }
    final nextOwner = auth.status == AuthSessionStatus.authenticated
        ? normalizeHydrationReminderOwner(auth.userId)
        : null;
    unawaited(syncOwner(nextOwner));
  }

  /// Synchronizes the active owner account.
  ///
  /// When [ownerUserId] is `null`, immediately clears transient in-memory
  /// hydration progress and scheduling state and invokes native
  /// `clearActiveOwner`, keeping dormant per-owner settings preserved.
  /// When [ownerUserId] changes to a new owner, activates that owner natively,
  /// restores their preserved native settings, and optionally syncs today's
  /// hydration progress and goal.
  Future<void> syncOwner(String? ownerUserId, {bool syncProgress = true}) {
    if (_disposed) return Future<void>.value();
    final nextOwner = normalizeHydrationReminderOwner(ownerUserId);

    if (nextOwner == null) {
      if (_hasInFlightOwnerTarget &&
          _inFlightOwnerTarget == null &&
          _inFlightOwnerSync != null) {
        return _inFlightOwnerSync!;
      }
      if (_activeOwnerUserId == null &&
          _hasSettledSignedOut &&
          _inFlightOwnerSync == null) {
        return Future<void>.value();
      }

      if (_activeOwnerUserId != null) {
        _ownerGeneration++;
      } else {
        _ownerGeneration++;
      }
      _inFlightResumeRefresh = null;
      _inFlightResumeKey = null;
      _hasSettledSignedOut = true;
      _resetOwnerScopedState(
        nextOwner: null,
        nextStatus: HydrationReminderControllerStatus.ready,
        preservePendingDestination: false,
      );

      final generation = _ownerGeneration;
      final completer = Completer<void>();
      final future = completer.future;
      _hasInFlightOwnerTarget = true;
      _inFlightOwnerTarget = null;
      _inFlightOwnerSync = future;

      _enqueue(() async {
        try {
          if (_disposed || generation != _ownerGeneration) return;
          final result = await _safeClearActiveOwner();
          if (_disposed || generation != _ownerGeneration) return;
          switch (result) {
            case HydrationReminderSuccess<HydrationReminderSchedulingState>(
              :final value,
            ):
              if (!value.isSchemaSupported) {
                _status = HydrationReminderControllerStatus.unavailable;
              } else {
                _status = HydrationReminderControllerStatus.ready;
              }
              _permission = value.permission;
              _schedulingState = value;
              _lastErrorKind = null;
              _lastValidationError = null;
              _errorMessage = null;
              _notifySafely();
            case HydrationReminderFailure<HydrationReminderSchedulingState>(
              :final kind,
            ):
              if (kind == HydrationReminderFailureKind.unsupportedPlatform ||
                  kind == HydrationReminderFailureKind.unavailable) {
                _status = HydrationReminderControllerStatus.unavailable;
                _permission =
                    const HydrationNotificationPermissionSnapshot.unavailable();
              } else {
                _status = HydrationReminderControllerStatus.error;
                _lastErrorKind = kind;
                _errorMessage = _messageForFailure(kind);
              }
              _notifySafely();
          }
        } finally {
          if (identical(_inFlightOwnerSync, future)) {
            _inFlightOwnerSync = null;
            _hasInFlightOwnerTarget = false;
            _inFlightOwnerTarget = null;
          }
          if (!completer.isCompleted) {
            completer.complete();
          }
        }
      });

      return future;
    }

    if (_hasInFlightOwnerTarget &&
        _inFlightOwnerTarget == nextOwner &&
        _inFlightOwnerSync != null) {
      return _inFlightOwnerSync!;
    }

    final todayKey = formatHydrationDate(hydrationCalendarDate(_now()));
    if (_activeOwnerUserId == nextOwner &&
        _status == HydrationReminderControllerStatus.ready &&
        _schedulingState != null &&
        _syncedDateKey == todayKey) {
      return Future<void>.value();
    }

    final wasSignedOut = _hasSettledSignedOut;
    final previousOwner = _activeOwnerUserId;
    _hasSettledSignedOut = false;
    final ownerChanged = previousOwner != nextOwner;
    if (ownerChanged) {
      _ownerGeneration++;
      _inFlightResumeRefresh = null;
      _inFlightResumeKey = null;
      _resetOwnerScopedState(
        nextOwner: nextOwner,
        nextStatus: HydrationReminderControllerStatus.loading,
        preservePendingDestination: previousOwner == null && !wasSignedOut,
      );
    } else if (_status == HydrationReminderControllerStatus.initial ||
        _schedulingState == null) {
      _status = HydrationReminderControllerStatus.loading;
      _notifySafely();
    }

    final generation = _ownerGeneration;
    final completer = Completer<void>();
    final future = completer.future;
    _hasInFlightOwnerTarget = true;
    _inFlightOwnerTarget = nextOwner;
    _inFlightOwnerSync = future;

    _enqueue(() async {
      try {
        if (_disposed ||
            generation != _ownerGeneration ||
            _activeOwnerUserId != nextOwner) {
          return;
        }
        final activateResult = await _safeActivateOwner(nextOwner);
        if (_disposed ||
            generation != _ownerGeneration ||
            _activeOwnerUserId != nextOwner) {
          return;
        }

        switch (activateResult) {
          case HydrationReminderFailure<HydrationReminderSchedulingState>(
            :final kind,
            :final schedulingState,
            :final validationError,
          ):
            if (kind == HydrationReminderFailureKind.unsupportedPlatform ||
                kind == HydrationReminderFailureKind.unavailable) {
              _status = HydrationReminderControllerStatus.unavailable;
              _permission =
                  const HydrationNotificationPermissionSnapshot.unavailable();
              _lastErrorKind = kind;
              _lastValidationError = validationError;
              _errorMessage = null;
              _notifySafely();
              return;
            }
            if (schedulingState != null) {
              _applySchedulingState(schedulingState, expectedOwner: nextOwner);
            }
            _status = HydrationReminderControllerStatus.error;
            _lastErrorKind = kind;
            _lastValidationError = validationError;
            _errorMessage = _messageForFailure(
              kind,
              validationError: validationError,
            );
            _notifySafely();
            return;
          case HydrationReminderSuccess<HydrationReminderSchedulingState>(
            :final value,
          ):
            _applySchedulingState(value, expectedOwner: nextOwner);
            if (!value.isSchemaSupported) {
              _status = HydrationReminderControllerStatus.unavailable;
              _lastErrorKind = HydrationReminderFailureKind.storageError;
              _errorMessage = _messageForFailure(
                HydrationReminderFailureKind.storageError,
              );
              _notifySafely();
              return;
            }
            _status = HydrationReminderControllerStatus.ready;
            _lastErrorKind = null;
            _lastValidationError = null;
            _errorMessage = null;
        }

        if (syncProgress) {
          await _syncHydrationSnapshotLocked(
            expectedOwner: nextOwner,
            generation: generation,
          );
        }
        if (_disposed ||
            generation != _ownerGeneration ||
            _activeOwnerUserId != nextOwner) {
          return;
        }
        _notifySafely();
      } finally {
        if (identical(_inFlightOwnerSync, future)) {
          _inFlightOwnerSync = null;
          _hasInFlightOwnerTarget = false;
          _inFlightOwnerTarget = null;
        }
        if (!completer.isCompleted) {
          completer.complete();
        }
      }
    });

    return future;
  }

  /// Refreshes notification permission, channel state, and native scheduling
  /// diagnostics on app resume without triggering OS permission prompts or
  /// unnecessary settings writes, then reconciles daily hydration progress
  /// when a rollover or configured repository sync is needed.
  ///
  /// Concurrent calls within the same owner generation and local calendar day
  /// coalesce into a single refresh request unless [force] is `true`.
  Future<void> handleAppResumed() => refreshScheduleAndProgress();

  Future<void> refreshScheduleAndProgress({bool force = false}) {
    if (_disposed) return Future<void>.value();
    final owner = _activeOwnerUserId;
    final now = _now();
    final todayKey = formatHydrationDate(hydrationCalendarDate(now));
    final resumeKey = '$_ownerGeneration:${owner ?? 'signed_out'}:$todayKey';
    final existing = _inFlightResumeRefresh;
    if (!force && existing != null && _inFlightResumeKey == resumeKey) {
      return existing;
    }

    final generation = _ownerGeneration;
    final completer = Completer<void>();
    final future = completer.future;
    _inFlightResumeKey = resumeKey;
    _inFlightResumeRefresh = future;

    _enqueue(() async {
      try {
        if (_disposed ||
            generation != _ownerGeneration ||
            _activeOwnerUserId != owner) {
          return;
        }

        // Always perform a read-only refresh of scheduling diagnostics,
        // permission, and channel state even when scheduling state is cached
        // or the hydration snapshot sync cannot run/fails.
        final diagResult = await _safeGetSchedulingState();
        if (_disposed ||
            generation != _ownerGeneration ||
            _activeOwnerUserId != owner) {
          return;
        }

        var canContinueSnapshotSync = true;
        switch (diagResult) {
          case HydrationReminderSuccess<HydrationReminderSchedulingState>(
            :final value,
          ):
            if (owner != null) {
              if (value.activeOwnerUserId != null &&
                  !_sameOwner(value.activeOwnerUserId, owner)) {
                _schedulingState = null;
                _status = HydrationReminderControllerStatus.error;
                _lastErrorKind = HydrationReminderFailureKind.ownerMismatch;
                _lastValidationError = null;
                _errorMessage = _messageForFailure(
                  HydrationReminderFailureKind.ownerMismatch,
                );
                _notifySafely();
                return;
              }
              if (!value.hasActiveOwner && _schedulingState == null) {
                final activateResult = await _safeActivateOwner(owner);
                if (_disposed ||
                    generation != _ownerGeneration ||
                    _activeOwnerUserId != owner) {
                  return;
                }
                if (activateResult case HydrationReminderSuccess<
                  HydrationReminderSchedulingState
                >(
                  value: final activatedValue,
                )) {
                  _applySchedulingState(activatedValue, expectedOwner: owner);
                  if (!activatedValue.isSchemaSupported) {
                    _status = HydrationReminderControllerStatus.unavailable;
                    _lastErrorKind = HydrationReminderFailureKind.storageError;
                    _lastValidationError = null;
                    _errorMessage = _messageForFailure(
                      HydrationReminderFailureKind.storageError,
                    );
                    _notifySafely();
                    return;
                  }
                  _status = HydrationReminderControllerStatus.ready;
                  _lastErrorKind = null;
                  _lastValidationError = null;
                  _errorMessage = null;
                } else if (activateResult case HydrationReminderFailure<
                  HydrationReminderSchedulingState
                >(
                  :final kind,
                  :final schedulingState,
                )) {
                  if (kind ==
                          HydrationReminderFailureKind.unsupportedPlatform ||
                      kind == HydrationReminderFailureKind.unavailable) {
                    _schedulingState = null;
                    _permission =
                        const HydrationNotificationPermissionSnapshot.unavailable();
                    _status = HydrationReminderControllerStatus.unavailable;
                    _lastErrorKind = kind;
                    _lastValidationError = null;
                    _errorMessage = null;
                    _notifySafely();
                    return;
                  }
                  if (schedulingState != null) {
                    _applySchedulingState(
                      schedulingState,
                      expectedOwner: owner,
                    );
                  } else {
                    await _refreshPermissionFallbackLocked(
                      expectedOwner: owner,
                      generation: generation,
                    );
                    if (_disposed ||
                        generation != _ownerGeneration ||
                        _activeOwnerUserId != owner) {
                      return;
                    }
                  }
                  _status = HydrationReminderControllerStatus.error;
                  _lastErrorKind = kind;
                  _lastValidationError = null;
                  _errorMessage = _messageForFailure(kind);
                  canContinueSnapshotSync = false;
                }
              } else {
                _applySchedulingState(value, expectedOwner: owner);
                if (!value.isSchemaSupported) {
                  _status = HydrationReminderControllerStatus.unavailable;
                  _lastErrorKind = HydrationReminderFailureKind.storageError;
                  _lastValidationError = null;
                  _errorMessage = _messageForFailure(
                    HydrationReminderFailureKind.storageError,
                  );
                  _notifySafely();
                  return;
                }
                _status = HydrationReminderControllerStatus.ready;
                _lastErrorKind = null;
                _lastValidationError = null;
                _errorMessage = null;
              }
            } else {
              if (!value.hasActiveOwner) {
                _schedulingState = value;
              }
              _permission = value.permission;
              if (!value.isSchemaSupported) {
                _status = HydrationReminderControllerStatus.unavailable;
                _lastErrorKind = HydrationReminderFailureKind.storageError;
                _lastValidationError = null;
                _errorMessage = _messageForFailure(
                  HydrationReminderFailureKind.storageError,
                );
              } else {
                _status = HydrationReminderControllerStatus.ready;
                _lastErrorKind = null;
                _lastValidationError = null;
                _errorMessage = null;
              }
              _notifySafely();
              return;
            }
          case HydrationReminderFailure<HydrationReminderSchedulingState>(
            :final kind,
            :final schedulingState,
            :final validationError,
          ):
            if (kind == HydrationReminderFailureKind.unsupportedPlatform ||
                kind == HydrationReminderFailureKind.unavailable) {
              _schedulingState = null;
              _permission =
                  const HydrationNotificationPermissionSnapshot.unavailable();
              _status = HydrationReminderControllerStatus.unavailable;
              _lastErrorKind = kind;
              _lastValidationError = validationError;
              _errorMessage = null;
              _notifySafely();
              return;
            }
            if (schedulingState != null) {
              if (owner != null) {
                _applySchedulingState(schedulingState, expectedOwner: owner);
              } else {
                _schedulingState = schedulingState;
                _permission = schedulingState.permission;
              }
            } else {
              await _refreshPermissionFallbackLocked(
                expectedOwner: owner,
                generation: generation,
              );
              if (_disposed ||
                  generation != _ownerGeneration ||
                  _activeOwnerUserId != owner) {
                return;
              }
            }
            _status = HydrationReminderControllerStatus.error;
            _lastErrorKind = kind;
            _lastValidationError = validationError;
            _errorMessage = _messageForFailure(
              kind,
              validationError: validationError,
            );
            canContinueSnapshotSync = false;
        }

        if (owner != null &&
            canContinueSnapshotSync &&
            (_syncedDateKey != todayKey ||
                _entryRepository != null ||
                _goalRepository != null)) {
          await _syncHydrationSnapshotLocked(
            expectedOwner: owner,
            generation: generation,
            now: now,
          );
          if (_disposed ||
              generation != _ownerGeneration ||
              _activeOwnerUserId != owner) {
            return;
          }
        }
        _notifySafely();
      } finally {
        if (identical(_inFlightResumeRefresh, future)) {
          _inFlightResumeRefresh = null;
          _inFlightResumeKey = null;
        }
        if (!completer.isCompleted) {
          completer.complete();
        }
      }
    });

    return future;
  }

  /// Synchronizes today's authoritative intake and daily goal to Android after
  /// logging, editing, deleting, or modifying goal settings.
  ///
  /// When [knownTotalMl] (for today) or [hasKnownGoal] are provided by the
  /// mutating surface, avoids redundant repository reads while still never
  /// fabricating `0 ml` when intake reads fail.
  Future<void> syncHydrationProgress({
    int? knownTotalMl,
    DateTime? knownTotalDate,
    HydrationGoal? knownGoal,
    bool hasKnownGoal = false,
  }) {
    if (_disposed) return Future<void>.value();
    final owner = _activeOwnerUserId;
    if (owner == null) return Future<void>.value();

    final generation = _ownerGeneration;
    final completer = Completer<void>();

    _enqueue(() async {
      try {
        if (_disposed ||
            generation != _ownerGeneration ||
            _activeOwnerUserId != owner) {
          return;
        }
        await _syncHydrationSnapshotLocked(
          expectedOwner: owner,
          generation: generation,
          overrideTotalMl: knownTotalMl,
          overrideTotalDate: knownTotalDate,
          overrideGoal: knownGoal,
          hasOverrideGoal: hasKnownGoal,
        );
        if (_disposed ||
            generation != _ownerGeneration ||
            _activeOwnerUserId != owner) {
          return;
        }
        _notifySafely();
      } finally {
        if (!completer.isCompleted) {
          completer.complete();
        }
      }
    });

    return completer.future;
  }

  /// Persists and activates validated [nextSettings] for the current signed-in
  /// owner, reconciling the Android single-next-alarm schedule immediately.
  Future<HydrationReminderResult<HydrationReminderSchedulingState>>
  saveSettings(HydrationReminderSettings nextSettings) {
    if (_disposed) {
      return Future<
        HydrationReminderResult<HydrationReminderSchedulingState>
      >.value(
        const HydrationReminderFailure<HydrationReminderSchedulingState>(
          HydrationReminderFailureKind.unavailable,
        ),
      );
    }
    final owner = _activeOwnerUserId;
    if (owner == null) {
      return Future<
        HydrationReminderResult<HydrationReminderSchedulingState>
      >.value(
        const HydrationReminderFailure<HydrationReminderSchedulingState>(
          HydrationReminderFailureKind.invalidOwner,
        ),
      );
    }

    final generation = _ownerGeneration;
    final completer =
        Completer<HydrationReminderResult<HydrationReminderSchedulingState>>();

    _isSaving = true;
    _lastErrorKind = null;
    _lastValidationError = null;
    _errorMessage = null;
    _notifySafely();

    _enqueue(() async {
      try {
        if (_disposed ||
            generation != _ownerGeneration ||
            _activeOwnerUserId != owner) {
          completer.complete(
            const HydrationReminderFailure<HydrationReminderSchedulingState>(
              HydrationReminderFailureKind.ownerMismatch,
            ),
          );
          return;
        }

        final todayKey = formatHydrationDate(hydrationCalendarDate(_now()));
        final freshSnapshot =
            _hydrationSnapshot != null &&
                _hydrationSnapshot!.isFreshForDate(todayKey)
            ? _hydrationSnapshot
            : null;

        final result = await _safeSaveAndActivateSettings(
          ownerUserId: owner,
          settings: nextSettings,
          snapshot: freshSnapshot,
        );

        if (_disposed ||
            generation != _ownerGeneration ||
            _activeOwnerUserId != owner) {
          completer.complete(
            const HydrationReminderFailure<HydrationReminderSchedulingState>(
              HydrationReminderFailureKind.ownerMismatch,
            ),
          );
          return;
        }

        switch (result) {
          case HydrationReminderSuccess<HydrationReminderSchedulingState>(
            :final value,
          ):
            _applySchedulingState(value, expectedOwner: owner);
            _status = value.isSchemaSupported
                ? HydrationReminderControllerStatus.ready
                : HydrationReminderControllerStatus.unavailable;
            _lastErrorKind = null;
            _lastValidationError = null;
            _errorMessage = null;
            completer.complete(result);
          case HydrationReminderFailure<HydrationReminderSchedulingState>(
            :final kind,
            :final schedulingState,
            :final validationError,
          ):
            if (schedulingState != null) {
              _applySchedulingState(schedulingState, expectedOwner: owner);
            }
            _status =
                (kind == HydrationReminderFailureKind.unsupportedPlatform ||
                    kind == HydrationReminderFailureKind.unavailable)
                ? HydrationReminderControllerStatus.unavailable
                : HydrationReminderControllerStatus.error;
            _lastErrorKind = kind;
            _lastValidationError = validationError;
            _errorMessage =
                kind == HydrationReminderFailureKind.unsupportedPlatform
                ? null
                : _messageForFailure(kind, validationError: validationError);
            completer.complete(result);
        }
      } finally {
        if (!_disposed && generation == _ownerGeneration) {
          _isSaving = false;
          _notifySafely();
        }
        if (!completer.isCompleted) {
          completer.complete(
            const HydrationReminderFailure<HydrationReminderSchedulingState>(
              HydrationReminderFailureKind.unexpected,
            ),
          );
        }
      }
    });

    return completer.future;
  }

  /// Disables reminders and cancels any pending alarm and active notification
  /// for the active owner while preserving saved window/interval preferences.
  Future<HydrationReminderResult<HydrationReminderSchedulingState>>
  disableReminders() {
    if (_disposed) {
      return Future<
        HydrationReminderResult<HydrationReminderSchedulingState>
      >.value(
        const HydrationReminderFailure<HydrationReminderSchedulingState>(
          HydrationReminderFailureKind.unavailable,
        ),
      );
    }
    final owner = _activeOwnerUserId;
    if (owner == null) {
      return Future<
        HydrationReminderResult<HydrationReminderSchedulingState>
      >.value(
        const HydrationReminderFailure<HydrationReminderSchedulingState>(
          HydrationReminderFailureKind.invalidOwner,
        ),
      );
    }

    final generation = _ownerGeneration;
    final completer =
        Completer<HydrationReminderResult<HydrationReminderSchedulingState>>();

    _isSaving = true;
    _lastErrorKind = null;
    _lastValidationError = null;
    _errorMessage = null;
    _notifySafely();

    _enqueue(() async {
      try {
        if (_disposed ||
            generation != _ownerGeneration ||
            _activeOwnerUserId != owner) {
          completer.complete(
            const HydrationReminderFailure<HydrationReminderSchedulingState>(
              HydrationReminderFailureKind.ownerMismatch,
            ),
          );
          return;
        }
        final result = await _safeDisableAndCancel(ownerUserId: owner);
        if (_disposed ||
            generation != _ownerGeneration ||
            _activeOwnerUserId != owner) {
          completer.complete(
            const HydrationReminderFailure<HydrationReminderSchedulingState>(
              HydrationReminderFailureKind.ownerMismatch,
            ),
          );
          return;
        }
        switch (result) {
          case HydrationReminderSuccess<HydrationReminderSchedulingState>(
            :final value,
          ):
            _applySchedulingState(value, expectedOwner: owner);
            _status = value.isSchemaSupported
                ? HydrationReminderControllerStatus.ready
                : HydrationReminderControllerStatus.unavailable;
            _lastErrorKind = null;
            _lastValidationError = null;
            _errorMessage = null;
            completer.complete(result);
          case HydrationReminderFailure<HydrationReminderSchedulingState>(
            :final kind,
            :final schedulingState,
          ):
            if (schedulingState != null) {
              _applySchedulingState(schedulingState, expectedOwner: owner);
            }
            _status =
                (kind == HydrationReminderFailureKind.unsupportedPlatform ||
                    kind == HydrationReminderFailureKind.unavailable)
                ? HydrationReminderControllerStatus.unavailable
                : HydrationReminderControllerStatus.error;
            _lastErrorKind = kind;
            _errorMessage =
                kind == HydrationReminderFailureKind.unsupportedPlatform
                ? null
                : _messageForFailure(kind);
            completer.complete(result);
        }
      } finally {
        if (!_disposed && generation == _ownerGeneration) {
          _isSaving = false;
          _notifySafely();
        }
        if (!completer.isCompleted) {
          completer.complete(
            const HydrationReminderFailure<HydrationReminderSchedulingState>(
              HydrationReminderFailureKind.unexpected,
            ),
          );
        }
      }
    });

    return completer.future;
  }

  /// Refreshes the full native scheduling state and delivery diagnostics
  /// without modifying saved settings or triggering an OS permission prompt.
  Future<HydrationReminderResult<HydrationReminderSchedulingState>>
  refreshSchedulingState() {
    if (_disposed) {
      return Future<
        HydrationReminderResult<HydrationReminderSchedulingState>
      >.value(
        const HydrationReminderFailure<HydrationReminderSchedulingState>(
          HydrationReminderFailureKind.unavailable,
        ),
      );
    }
    final generation = _ownerGeneration;
    final owner = _activeOwnerUserId;
    final completer =
        Completer<HydrationReminderResult<HydrationReminderSchedulingState>>();

    _enqueue(() async {
      try {
        if (_disposed ||
            generation != _ownerGeneration ||
            _activeOwnerUserId != owner) {
          completer.complete(
            const HydrationReminderFailure<HydrationReminderSchedulingState>(
              HydrationReminderFailureKind.ownerMismatch,
            ),
          );
          return;
        }
        final result = await _safeGetSchedulingState();
        if (_disposed ||
            generation != _ownerGeneration ||
            _activeOwnerUserId != owner) {
          completer.complete(
            const HydrationReminderFailure<HydrationReminderSchedulingState>(
              HydrationReminderFailureKind.ownerMismatch,
            ),
          );
          return;
        }

        switch (result) {
          case HydrationReminderSuccess<HydrationReminderSchedulingState>(
            :final value,
          ):
            if (owner != null) {
              if (value.activeOwnerUserId != null &&
                  !_sameOwner(value.activeOwnerUserId, owner)) {
                _schedulingState = null;
                _status = HydrationReminderControllerStatus.error;
                _lastErrorKind = HydrationReminderFailureKind.ownerMismatch;
                _lastValidationError = null;
                _errorMessage = _messageForFailure(
                  HydrationReminderFailureKind.ownerMismatch,
                );
                _notifySafely();
                completer.complete(
                  const HydrationReminderFailure<
                    HydrationReminderSchedulingState
                  >(HydrationReminderFailureKind.ownerMismatch),
                );
                return;
              }
              _applySchedulingState(value, expectedOwner: owner);
            } else {
              _schedulingState = value;
              _permission = value.permission;
            }
            if (!value.isSchemaSupported) {
              _status = HydrationReminderControllerStatus.unavailable;
              _lastErrorKind = HydrationReminderFailureKind.storageError;
              _lastValidationError = null;
              _errorMessage = _messageForFailure(
                HydrationReminderFailureKind.storageError,
              );
            } else {
              _status = HydrationReminderControllerStatus.ready;
              _lastErrorKind = null;
              _lastValidationError = null;
              _errorMessage = null;
            }
            _notifySafely();
            completer.complete(result);
          case HydrationReminderFailure<HydrationReminderSchedulingState>(
            :final kind,
            :final schedulingState,
            :final validationError,
          ):
            if (kind == HydrationReminderFailureKind.unsupportedPlatform ||
                kind == HydrationReminderFailureKind.unavailable) {
              _schedulingState = null;
              _permission =
                  const HydrationNotificationPermissionSnapshot.unavailable();
              _status = HydrationReminderControllerStatus.unavailable;
              _lastErrorKind = kind;
              _lastValidationError = validationError;
              _errorMessage = null;
              _notifySafely();
              completer.complete(result);
              return;
            }
            if (schedulingState != null) {
              if (owner != null) {
                _applySchedulingState(schedulingState, expectedOwner: owner);
              } else {
                _schedulingState = schedulingState;
                _permission = schedulingState.permission;
              }
            } else {
              _schedulingState = null;
              await _refreshPermissionFallbackLocked(
                expectedOwner: owner,
                generation: generation,
              );
              if (_disposed ||
                  generation != _ownerGeneration ||
                  _activeOwnerUserId != owner) {
                completer.complete(
                  const HydrationReminderFailure<
                    HydrationReminderSchedulingState
                  >(HydrationReminderFailureKind.ownerMismatch),
                );
                return;
              }
            }
            _status = HydrationReminderControllerStatus.error;
            _lastErrorKind = kind;
            _lastValidationError = validationError;
            _errorMessage = _messageForFailure(
              kind,
              validationError: validationError,
            );
            _notifySafely();
            completer.complete(result);
        }
      } finally {
        if (!completer.isCompleted) {
          completer.complete(
            const HydrationReminderFailure<HydrationReminderSchedulingState>(
              HydrationReminderFailureKind.unexpected,
            ),
          );
        }
      }
    });

    return completer.future;
  }

  /// Checks current Android notification permission and channel state without
  /// triggering an OS permission prompt.
  Future<HydrationReminderResult<HydrationNotificationPermissionSnapshot>>
  refreshPermission() {
    if (_disposed) {
      return Future<
        HydrationReminderResult<HydrationNotificationPermissionSnapshot>
      >.value(
        const HydrationReminderFailure<HydrationNotificationPermissionSnapshot>(
          HydrationReminderFailureKind.unavailable,
        ),
      );
    }
    final generation = _ownerGeneration;
    final owner = _activeOwnerUserId;
    final completer =
        Completer<
          HydrationReminderResult<HydrationNotificationPermissionSnapshot>
        >();

    _enqueue(() async {
      try {
        final result = await _safeCheckPermission();
        if (_disposed ||
            generation != _ownerGeneration ||
            _activeOwnerUserId != owner) {
          completer.complete(result);
          return;
        }
        switch (result) {
          case HydrationReminderSuccess<
            HydrationNotificationPermissionSnapshot
          >(:final value):
            if (_permission != value) {
              _permission = value;
              _notifySafely();
            }
          case HydrationReminderFailure<
            HydrationNotificationPermissionSnapshot
          >(:final kind):
            if (kind == HydrationReminderFailureKind.unsupportedPlatform ||
                kind == HydrationReminderFailureKind.unavailable) {
              const unavailable =
                  HydrationNotificationPermissionSnapshot.unavailable();
              if (_permission != unavailable) {
                _permission = unavailable;
                _notifySafely();
              }
            }
        }
        completer.complete(result);
      } finally {
        if (!completer.isCompleted) {
          completer.complete(
            const HydrationReminderFailure<
              HydrationNotificationPermissionSnapshot
            >(HydrationReminderFailureKind.unexpected),
          );
        }
      }
    });

    return completer.future;
  }

  /// Triggers an OS notification permission request **only** from an explicit
  /// user action and reconciles the active owner's reminder schedule if granted.
  Future<HydrationReminderResult<HydrationNotificationPermissionSnapshot>>
  requestPermission() {
    if (_disposed) {
      return Future<
        HydrationReminderResult<HydrationNotificationPermissionSnapshot>
      >.value(
        const HydrationReminderFailure<HydrationNotificationPermissionSnapshot>(
          HydrationReminderFailureKind.unavailable,
        ),
      );
    }
    final existing = _inFlightPermissionRequest;
    if (existing != null) return existing;

    final completer =
        Completer<
          HydrationReminderResult<HydrationNotificationPermissionSnapshot>
        >();
    final future = completer.future;
    _inFlightPermissionRequest = future;
    _isRequestingPermission = true;
    _notifySafely();

    final generation = _ownerGeneration;
    final owner = _activeOwnerUserId;

    _enqueue(() async {
      try {
        final result = await _safeRequestPermission();
        if (_disposed || generation != _ownerGeneration) {
          completer.complete(result);
          return;
        }
        if (result case HydrationReminderSuccess<
          HydrationNotificationPermissionSnapshot
        >(
          :final value,
        )) {
          _permission = value;
          if (owner != null &&
              _activeOwnerUserId == owner &&
              _settings.enabled &&
              value.canShowNotification) {
            final synced = await _safeActivateOwner(owner);
            if (!_disposed &&
                generation == _ownerGeneration &&
                _activeOwnerUserId == owner &&
                synced
                    is HydrationReminderSuccess<
                      HydrationReminderSchedulingState
                    >) {
              _applySchedulingState(synced.value, expectedOwner: owner);
            }
          }
        }
        completer.complete(result);
      } finally {
        if (identical(_inFlightPermissionRequest, future)) {
          _inFlightPermissionRequest = null;
        }
        if (!_disposed) {
          _isRequestingPermission = false;
          _notifySafely();
        }
        if (!completer.isCompleted) {
          completer.complete(
            const HydrationReminderFailure<
              HydrationNotificationPermissionSnapshot
            >(HydrationReminderFailureKind.unexpected),
          );
        }
      }
    });

    return future;
  }

  Future<HydrationReminderResult<bool>> openNotificationSettings() async {
    if (_disposed) {
      return const HydrationReminderFailure<bool>(
        HydrationReminderFailureKind.unavailable,
      );
    }
    try {
      return await _reminderRepository.openNotificationSettings();
    } on Object {
      return const HydrationReminderFailure<bool>(
        HydrationReminderFailureKind.unexpected,
      );
    }
  }

  Future<String?> consumePendingDestination() =>
      _reminderRepository.consumePendingDestination();

  void setDestinationHandler(void Function(String destination)? handler) {
    if (_disposed) return;
    _isDestinationListenerActive = handler != null;
    _reminderRepository.setDestinationHandler(handler);
  }

  /// Registers a warm-start listener and checks once for any pending cold-start
  /// hydration notification destination without prompting for permissions.
  Future<void> startDestinationListening() async {
    if (_disposed || _isDestinationListenerActive) return;
    _isDestinationListenerActive = true;
    _reminderRepository.setDestinationHandler(_handleNativeDestination);
    try {
      final initialDestination = await _reminderRepository
          .consumePendingDestination();
      if (_disposed) return;
      if (initialDestination != null) {
        _handleNativeDestination(initialDestination);
      }
    } on Object {
      // Destination consumption failures must never disrupt app startup.
    }
  }

  void _handleNativeDestination(String destination) {
    if (_disposed) return;
    final normalized = destination.trim();
    if (normalized !=
        MethodChannelHydrationReminderService.destinationHydration) {
      return;
    }
    final auth = _authController;
    if (auth != null &&
        auth.status != AuthSessionStatus.initializing &&
        auth.status != AuthSessionStatus.authenticated &&
        auth.status != AuthSessionStatus.unavailable) {
      _pendingDestination = null;
      return;
    }
    if (auth == null && _hasSettledSignedOut && _activeOwnerUserId == null) {
      _pendingDestination = null;
      return;
    }
    if (_openHydrationPageCount > 0) {
      return;
    }
    _pendingDestination = normalized;
    _notifySafely();
  }

  /// Consumes and clears the buffered hydration notification destination only
  /// when an active authenticated owner is available.
  String? takePendingDestinationIfReady({String? expectedOwnerUserId}) {
    if (_disposed) return null;
    final destination = _pendingDestination;
    if (destination == null) return null;
    final auth = _authController;
    if (auth != null && auth.status != AuthSessionStatus.authenticated) {
      if (auth.status != AuthSessionStatus.initializing &&
          auth.status != AuthSessionStatus.unavailable) {
        _pendingDestination = null;
      }
      return null;
    }
    final activeOwner = _activeOwnerUserId;
    if (activeOwner == null) return null;
    if (expectedOwnerUserId != null &&
        !_sameOwner(activeOwner, expectedOwnerUserId)) {
      return null;
    }
    _pendingDestination = null;
    return destination;
  }

  void clearPendingDestination() {
    if (_pendingDestination == null) return;
    _pendingDestination = null;
    _notifySafely();
  }

  void markHydrationPageOpened() {
    if (_disposed) return;
    _openHydrationPageCount++;
  }

  void markHydrationPageClosed() {
    if (_openHydrationPageCount > 0) {
      _openHydrationPageCount--;
    }
  }

  @visibleForTesting
  Future<void> waitForPendingOperations() async {
    Future<void>? current;
    while (!identical(current, _operationQueue)) {
      current = _operationQueue;
      if (current != null) {
        await current;
      }
    }
  }

  Future<void> _syncHydrationSnapshotLocked({
    required String expectedOwner,
    required int generation,
    DateTime? now,
    int? overrideTotalMl,
    DateTime? overrideTotalDate,
    HydrationGoal? overrideGoal,
    bool hasOverrideGoal = false,
  }) async {
    if (_disposed ||
        generation != _ownerGeneration ||
        _activeOwnerUserId != expectedOwner) {
      return;
    }

    _isSyncingProgress = true;
    final evaluationNow = now ?? _now();
    final today = hydrationCalendarDate(evaluationNow);
    final todayKey = formatHydrationDate(today);

    try {
      final existingSnapshot = _hydrationSnapshot;
      final hasFreshCachedSnapshot =
          existingSnapshot != null && existingSnapshot.isFreshForDate(todayKey);

      int? consumedMl;
      var intakeReadSucceeded = false;
      HydrationFailureKind? intakeFailureKind;

      if (overrideTotalMl != null &&
          overrideTotalMl >= 0 &&
          overrideTotalDate != null &&
          hydrationCalendarDate(overrideTotalDate) == today) {
        consumedMl = overrideTotalMl;
        intakeReadSucceeded = true;
      } else {
        final entriesRepo = _entryRepository;
        if (entriesRepo != null) {
          final totalResult = await _safeTotalForDate(entriesRepo, today);
          if (_disposed ||
              generation != _ownerGeneration ||
              _activeOwnerUserId != expectedOwner) {
            return;
          }
          switch (totalResult) {
            case HydrationSuccess<int>(:final value):
              if (value >= 0) {
                consumedMl = value;
                intakeReadSucceeded = true;
              } else {
                intakeFailureKind = HydrationFailureKind.invalidData;
              }
            case HydrationFailure<int>(:final kind):
              intakeFailureKind = kind;
          }
        }
      }

      int? targetMl;
      var goalReadSucceeded = false;
      var goalClearedAuthoritatively = false;

      if (hasOverrideGoal) {
        if (overrideGoal == null ||
            _sameOwner(overrideGoal.userId, expectedOwner)) {
          targetMl = overrideGoal?.targetMl;
          _lastKnownTargetMl = targetMl;
          goalReadSucceeded = true;
        }
      } else {
        final goalRepo = _goalRepository;
        if (goalRepo != null) {
          final goalResult = await _safeGetCurrentGoal(goalRepo);
          if (_disposed ||
              generation != _ownerGeneration ||
              _activeOwnerUserId != expectedOwner) {
            return;
          }
          switch (goalResult) {
            case HydrationSuccess<HydrationGoal?>(:final value):
              if (value != null && !_sameOwner(value.userId, expectedOwner)) {
                _lastKnownTargetMl = null;
                targetMl = null;
                goalClearedAuthoritatively = true;
              } else {
                targetMl = value?.targetMl;
                _lastKnownTargetMl = targetMl;
                goalReadSucceeded = true;
              }
            case HydrationFailure<HydrationGoal?>(:final kind):
              if (!_isTransientHydrationFailure(kind)) {
                _lastKnownTargetMl = null;
                targetMl = null;
                goalClearedAuthoritatively = true;
              } else {
                targetMl = _lastKnownTargetMl;
              }
          }
        }
      }

      if (_disposed ||
          generation != _ownerGeneration ||
          _activeOwnerUserId != expectedOwner) {
        return;
      }

      final isTransientIntakeFailure =
          intakeFailureKind != null &&
          _isTransientHydrationFailure(intakeFailureKind);

      // Preserve the cached local/native snapshot for today when an intake read
      // fails transiently (e.g., offline resume) so we never overwrite known
      // progress or silently unpause a goal-paused reminder.
      // When no fresh snapshot for today exists (initial load offline or local
      // midnight rollover) or an authoritative failure occurs, sync unknown
      // intake instead of carrying stale data across days or fabricating 0 ml.
      final HydrationDailySnapshot snapshot;
      if (intakeReadSucceeded) {
        snapshot = HydrationDailySnapshot.forDate(
          localDate: today,
          consumedMl: consumedMl,
          targetMl: targetMl,
          capturedAtEpochMs: evaluationNow.millisecondsSinceEpoch.clamp(
            0,
            0x7fffffffffffffff,
          ),
        );
      } else if (hasFreshCachedSnapshot &&
          (isTransientIntakeFailure || _entryRepository == null)) {
        final goalChangedAuthoritatively =
            (goalReadSucceeded || goalClearedAuthoritatively) &&
            targetMl != existingSnapshot.targetMl;
        if (!goalChangedAuthoritatively) {
          return;
        }
        snapshot = HydrationDailySnapshot.forDate(
          localDate: today,
          consumedMl: existingSnapshot.consumedMl,
          targetMl: targetMl,
          capturedAtEpochMs: existingSnapshot.capturedAtEpochMs,
        );
      } else {
        snapshot = HydrationDailySnapshot.unknownIntake(
          targetMl: targetMl,
          capturedAtEpochMs: evaluationNow.millisecondsSinceEpoch.clamp(
            0,
            0x7fffffffffffffff,
          ),
        );
      }

      final syncResult = await _safeSyncHydrationSnapshot(
        ownerUserId: expectedOwner,
        snapshot: snapshot,
      );
      if (_disposed ||
          generation != _ownerGeneration ||
          _activeOwnerUserId != expectedOwner) {
        return;
      }

      switch (syncResult) {
        case HydrationReminderSuccess<HydrationReminderSchedulingState>(
          :final value,
        ):
          _applySchedulingState(value, expectedOwner: expectedOwner);
          if (!intakeReadSucceeded && snapshot.consumedMl == null) {
            _hydrationSnapshot = snapshot;
          }
          if (intakeReadSucceeded && goalReadSucceeded) {
            _syncedDateKey = todayKey;
          } else {
            _syncedDateKey = intakeReadSucceeded ? todayKey : null;
          }
          if (!value.isSchemaSupported) {
            _status = HydrationReminderControllerStatus.unavailable;
          } else {
            _status = HydrationReminderControllerStatus.ready;
          }
          _lastErrorKind = null;
          _lastValidationError = null;
          _errorMessage = null;
        case HydrationReminderFailure<HydrationReminderSchedulingState>(
          :final kind,
          :final schedulingState,
        ):
          if (kind == HydrationReminderFailureKind.unsupportedPlatform ||
              kind == HydrationReminderFailureKind.unavailable) {
            _permission =
                const HydrationNotificationPermissionSnapshot.unavailable();
            _status = HydrationReminderControllerStatus.unavailable;
            _lastErrorKind = kind;
            _errorMessage = null;
            return;
          }
          if (schedulingState != null) {
            _applySchedulingState(
              schedulingState,
              expectedOwner: expectedOwner,
            );
          } else {
            if (!intakeReadSucceeded) {
              _hydrationSnapshot = snapshot;
            }
            await _refreshPermissionFallbackLocked(
              expectedOwner: expectedOwner,
              generation: generation,
            );
            if (_disposed ||
                generation != _ownerGeneration ||
                _activeOwnerUserId != expectedOwner) {
              return;
            }
          }
          _status = HydrationReminderControllerStatus.error;
          _lastErrorKind = kind;
          _errorMessage = _messageForFailure(kind);
      }
    } finally {
      _isSyncingProgress = false;
    }
  }

  Future<void> _refreshPermissionFallbackLocked({
    required String? expectedOwner,
    required int generation,
  }) async {
    final permResult = await _safeCheckPermission();
    if (_disposed ||
        generation != _ownerGeneration ||
        _activeOwnerUserId != expectedOwner) {
      return;
    }
    switch (permResult) {
      case HydrationReminderSuccess<HydrationNotificationPermissionSnapshot>(
        :final value,
      ):
        _permission = value;
      case HydrationReminderFailure<HydrationNotificationPermissionSnapshot>(
        :final kind,
      ):
        if (kind == HydrationReminderFailureKind.unsupportedPlatform ||
            kind == HydrationReminderFailureKind.unavailable) {
          _permission =
              const HydrationNotificationPermissionSnapshot.unavailable();
        }
    }
  }

  void _applySchedulingState(
    HydrationReminderSchedulingState state, {
    required String expectedOwner,
  }) {
    if (state.activeOwnerUserId != null &&
        !_sameOwner(state.activeOwnerUserId, expectedOwner)) {
      return;
    }
    _schedulingState = state;
    _permission = state.permission;
    if (state.settings != null) {
      _settings = state.settings!;
    }
    _hydrationSnapshot = state.hydrationSnapshot;
    _lastKnownTargetMl = state.hydrationSnapshot?.targetMl;
  }

  void _resetOwnerScopedState({
    required String? nextOwner,
    required HydrationReminderControllerStatus nextStatus,
    bool preservePendingDestination = false,
  }) {
    _activeOwnerUserId = nextOwner;
    _status = nextStatus;
    _settings = const HydrationReminderSettings.defaults();
    _hydrationSnapshot = null;
    _schedulingState = null;
    _lastKnownTargetMl = null;
    _syncedDateKey = null;
    _lastErrorKind = null;
    _lastValidationError = null;
    _errorMessage = null;
    _isSaving = false;
    _isSyncingProgress = false;
    if (!preservePendingDestination) {
      _pendingDestination = null;
    }
    _notifySafely();
  }

  void _enqueue(Future<void> Function() task) {
    final previous = _operationQueue;
    late final Future<void> queued;
    queued =
        (previous == null
                ? Future<void>.sync(task)
                : previous.then((_) => task()))
            .catchError((_) {
              // Reminder controller background failures must stay sanitized and non-fatal.
            });
    _operationQueue = queued;
    queued.whenComplete(() {
      if (identical(_operationQueue, queued)) {
        _operationQueue = null;
      }
    });
  }

  void _notifySafely() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  Future<HydrationReminderResult<HydrationReminderSchedulingState>>
  _safeActivateOwner(String ownerUserId) async {
    try {
      return await _reminderRepository.activateOwner(ownerUserId);
    } on Object {
      return const HydrationReminderFailure<HydrationReminderSchedulingState>(
        HydrationReminderFailureKind.unexpected,
      );
    }
  }

  Future<HydrationReminderResult<HydrationReminderSchedulingState>>
  _safeClearActiveOwner() async {
    try {
      return await _reminderRepository.clearActiveOwner();
    } on Object {
      return const HydrationReminderFailure<HydrationReminderSchedulingState>(
        HydrationReminderFailureKind.unexpected,
      );
    }
  }

  Future<HydrationReminderResult<HydrationReminderSchedulingState>>
  _safeGetSchedulingState() async {
    try {
      return await _reminderRepository.getSchedulingState();
    } on Object {
      return const HydrationReminderFailure<HydrationReminderSchedulingState>(
        HydrationReminderFailureKind.unexpected,
      );
    }
  }

  Future<HydrationReminderResult<HydrationReminderSchedulingState>>
  _safeSaveAndActivateSettings({
    required String ownerUserId,
    required HydrationReminderSettings settings,
    HydrationDailySnapshot? snapshot,
  }) async {
    try {
      return await _reminderRepository.saveAndActivateSettings(
        ownerUserId: ownerUserId,
        settings: settings,
        snapshot: snapshot,
      );
    } on Object {
      return const HydrationReminderFailure<HydrationReminderSchedulingState>(
        HydrationReminderFailureKind.unexpected,
      );
    }
  }

  Future<HydrationReminderResult<HydrationReminderSchedulingState>>
  _safeDisableAndCancel({required String ownerUserId}) async {
    try {
      return await _reminderRepository.disableAndCancel(
        ownerUserId: ownerUserId,
      );
    } on Object {
      return const HydrationReminderFailure<HydrationReminderSchedulingState>(
        HydrationReminderFailureKind.unexpected,
      );
    }
  }

  Future<HydrationReminderResult<HydrationReminderSchedulingState>>
  _safeSyncHydrationSnapshot({
    required String ownerUserId,
    required HydrationDailySnapshot snapshot,
  }) async {
    try {
      return await _reminderRepository.syncHydrationSnapshot(
        ownerUserId: ownerUserId,
        snapshot: snapshot,
      );
    } on Object {
      return const HydrationReminderFailure<HydrationReminderSchedulingState>(
        HydrationReminderFailureKind.unexpected,
      );
    }
  }

  Future<HydrationReminderResult<HydrationNotificationPermissionSnapshot>>
  _safeCheckPermission() async {
    try {
      return await _reminderRepository.checkPermission();
    } on Object {
      return const HydrationReminderFailure<
        HydrationNotificationPermissionSnapshot
      >(HydrationReminderFailureKind.unexpected);
    }
  }

  Future<HydrationReminderResult<HydrationNotificationPermissionSnapshot>>
  _safeRequestPermission() async {
    try {
      return await _reminderRepository.requestPermission();
    } on Object {
      return const HydrationReminderFailure<
        HydrationNotificationPermissionSnapshot
      >(HydrationReminderFailureKind.unexpected);
    }
  }

  Future<HydrationResult<int>> _safeTotalForDate(
    HydrationEntryRepository repo,
    DateTime date,
  ) async {
    try {
      return await repo.totalForDate(date);
    } on Object {
      return const HydrationFailure<int>(HydrationFailureKind.unexpected);
    }
  }

  Future<HydrationResult<HydrationGoal?>> _safeGetCurrentGoal(
    HydrationGoalRepository repo,
  ) async {
    try {
      return await repo.getCurrent();
    } on Object {
      return const HydrationFailure<HydrationGoal?>(
        HydrationFailureKind.unexpected,
      );
    }
  }

  static bool _isTransientHydrationFailure(HydrationFailureKind kind) =>
      kind == HydrationFailureKind.unavailable ||
      kind == HydrationFailureKind.unexpected ||
      kind == HydrationFailureKind.conflict;

  static bool _sameOwner(String? left, String? right) {
    final normalizedLeft = normalizeHydrationReminderOwner(left);
    final normalizedRight = normalizeHydrationReminderOwner(right);
    return normalizedLeft != null && normalizedLeft == normalizedRight;
  }

  static String _messageForFailure(
    HydrationReminderFailureKind kind, {
    HydrationReminderValidationError? validationError,
  }) {
    if (validationError != null) {
      return HydrationReminderSettings.messageForValidationError(
        validationError,
      );
    }
    return switch (kind) {
      HydrationReminderFailureKind.unsupportedPlatform =>
        'Hydration reminders are supported on Android devices only.',
      HydrationReminderFailureKind.unavailable =>
        'Hydration reminder scheduling is currently unavailable.',
      HydrationReminderFailureKind.invalidOwner ||
      HydrationReminderFailureKind.ownerMismatch =>
        'Sign in again to manage hydration reminders for your account.',
      HydrationReminderFailureKind.invalidSettings ||
      HydrationReminderFailureKind.invalidArguments =>
        'Check your hydration reminder window and interval settings.',
      HydrationReminderFailureKind.schedulingFailed => 'Reminder settings were saved, but the next Android reminder alarm could not be scheduled.',
      HydrationReminderFailureKind.storageError =>
        'Unable to read or save local hydration reminder settings.',
      HydrationReminderFailureKind.unexpected =>
        'Hydration reminders encountered an unexpected error. Please retry.',
    };
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _ownerGeneration++;
    _isDestinationListenerActive = false;
    _pendingDestination = null;
    _openHydrationPageCount = 0;
    _authController?.removeListener(_handleAuthSessionChanged);
    _authController = null;
    _reminderRepository.setDestinationHandler(null);
    super.dispose();
  }
}
