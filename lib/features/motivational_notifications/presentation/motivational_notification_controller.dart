import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../auth/domain/auth_session.dart';
import '../../auth/domain/auth_session_controller.dart';
import '../domain/motivational_notification_repository.dart';
import '../domain/motivational_notification_settings.dart';

enum MotivationalNotificationControllerStatus {
  initial,
  loading,
  ready,
  unavailable,
  error,
}

/// Lifecycle-aware coordinator managing Personalized Motivational Notification
/// state, authenticated-owner isolation, OS notification permissions, and
/// notification tap navigation.
///
/// Native Android SharedPreferences remain the single persistent copy of
/// per-owner motivational notification settings. Completely independent from
/// Steps, Hydration, Nutrition, and Workout controllers.
class MotivationalNotificationController extends ChangeNotifier {
  MotivationalNotificationController({required this._repository});

  final MotivationalNotificationRepository _repository;

  MotivationalNotificationControllerStatus _status =
      MotivationalNotificationControllerStatus.initial;
  String? _activeOwnerUserId;
  MotivationalNotificationState? _notificationState;
  MotivationalNotificationSettings _settings =
      const MotivationalNotificationSettings.defaults();
  MotivationalNotificationRuntimeState _runtimeState =
      const MotivationalNotificationRuntimeState.empty();
  MotivationalNotificationPermissionSnapshot _permission =
      const MotivationalNotificationPermissionSnapshot.unavailable();
  MotivationalNotificationFailureKind? _lastErrorKind;
  List<MotivationalSettingsValidationError> _lastValidationErrors =
      const <MotivationalSettingsValidationError>[];
  String? _errorMessage;

  bool _isSaving = false;
  bool _isRequestingPermission = false;
  bool _hasSettledSignedOut = false;
  bool _disposed = false;
  bool _isDestinationListenerActive = false;
  bool _consumedColdStartDestination = false;
  int _settingsPageOpenCount = 0;
  MotivationalNotificationDestination? _pendingDestination;

  int _ownerGeneration = 0;
  Future<void>? _operationQueue;
  Future<void>? _inFlightOwnerSync;
  String? _inFlightOwnerTarget;
  bool _hasInFlightOwnerTarget = false;
  Future<void>? _inFlightResumeRefresh;
  String? _inFlightResumeKey;
  Future<
    MotivationalNotificationResult<MotivationalNotificationPermissionSnapshot>
  >?
  _inFlightPermissionRequest;

  AuthSessionController? _authController;

  MotivationalNotificationControllerStatus get status => _status;
  String? get activeOwnerUserId => _activeOwnerUserId;
  MotivationalNotificationState? get notificationState => _notificationState;
  MotivationalNotificationSettings get settings => _settings;
  MotivationalNotificationRuntimeState get runtimeState => _runtimeState;
  MotivationalNotificationPermissionSnapshot get permission => _permission;
  MotivationalScheduleSyncStatus? get scheduleStatus =>
      _notificationState?.scheduleStatus;
  bool get hasPendingAlarm => _notificationState?.hasPendingAlarm ?? false;
  MotivationalPlanReason? get planReason => _notificationState?.planReason;
  int? get nextTriggerEpochMs => _notificationState?.nextTriggerEpochMs;
  String? get nextTriggerDateKey => _notificationState?.nextTriggerDateKey;

  MotivationalNotificationFailureKind? get lastErrorKind => _lastErrorKind;
  List<MotivationalSettingsValidationError> get lastValidationErrors =>
      _lastValidationErrors;
  String? get errorMessage => _errorMessage;

  bool get isSaving => _isSaving;
  bool get isRequestingPermission => _isRequestingPermission;
  bool get isBusy =>
      _status == MotivationalNotificationControllerStatus.loading ||
      _isSaving ||
      _isRequestingPermission;
  MotivationalNotificationDestination? get pendingDestination =>
      _pendingDestination;
  bool get isSettingsPageOpen => _settingsPageOpenCount > 0;
  bool get isDisposed => _disposed;

  void markSettingsPageOpened() {
    if (_disposed) return;
    _settingsPageOpenCount++;
  }

  void markSettingsPageClosed() {
    if (_settingsPageOpenCount > 0) {
      _settingsPageOpenCount--;
    }
  }

  /// Binds to [authController] so session restoration, sign-in, account
  /// switches, and sign-out activate/clear native motivational notification
  /// state while preserving dormant owners' persisted preferences on disk.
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
      return;
    }
    if (auth.status == AuthSessionStatus.unavailable) {
      // Transient auth restoration or stream errors must not clear the active
      // owner or cancel locally scheduled motivational notifications.
      return;
    }
    final nextOwner = auth.status == AuthSessionStatus.authenticated
        ? normalizeMotivationalNotificationOwner(auth.userId)
        : null;
    unawaited(syncOwner(nextOwner));
  }

  /// Synchronizes the active owner natively. Passing `null` signs out and
  /// cancels pending alarms/notifications without deleting dormant per-owner
  /// settings.
  Future<void> syncOwner(String? ownerUserId) {
    if (_disposed) return Future<void>.value();
    final normalized = normalizeMotivationalNotificationOwner(ownerUserId);

    if (normalized == null) {
      if (_hasInFlightOwnerTarget && _inFlightOwnerTarget == null) {
        return _inFlightOwnerSync ?? Future<void>.value();
      }
      if (!_hasInFlightOwnerTarget &&
          _activeOwnerUserId == null &&
          _hasSettledSignedOut) {
        return Future<void>.value();
      }
    } else {
      if (_hasInFlightOwnerTarget && _inFlightOwnerTarget == normalized) {
        return _inFlightOwnerSync ?? Future<void>.value();
      }
      if (!_hasInFlightOwnerTarget &&
          _activeOwnerUserId == normalized &&
          _status == MotivationalNotificationControllerStatus.ready) {
        return Future<void>.value();
      }
    }

    final wasSignedOut = _hasSettledSignedOut;
    final previousOwner = _activeOwnerUserId;
    final generation = ++_ownerGeneration;
    _inFlightOwnerTarget = normalized;
    _hasInFlightOwnerTarget = true;
    _hasSettledSignedOut = false;

    final ownerChanged = previousOwner != normalized;
    if (ownerChanged) {
      final preservePendingDestination =
          normalized != null && previousOwner == null && !wasSignedOut;
      if (!preservePendingDestination) {
        _pendingDestination = null;
      }
      _notificationState = null;
      _settings = const MotivationalNotificationSettings.defaults();
      _runtimeState = const MotivationalNotificationRuntimeState.empty();
      _permission =
          const MotivationalNotificationPermissionSnapshot.unavailable();
      _lastErrorKind = null;
      _lastValidationErrors = const <MotivationalSettingsValidationError>[];
      _errorMessage = null;
      _isSaving = false;
      _isRequestingPermission = false;
    }

    _activeOwnerUserId = normalized;
    _status = _repository.isSupported
        ? MotivationalNotificationControllerStatus.loading
        : MotivationalNotificationControllerStatus.unavailable;
    _notifySafely();

    final future = _enqueue(() async {
      if (!_isCurrentGeneration(generation)) return;

      if (!_repository.isSupported) {
        if (normalized == null) {
          _hasSettledSignedOut = true;
        }
        _status = MotivationalNotificationControllerStatus.unavailable;
        _notifySafely();
        return;
      }

      if (normalized == null) {
        final result = await _repository.signOut();
        if (!_isCurrentGeneration(generation)) return;
        _applySignOutResult(result);
        return;
      }

      final result = await _repository.activateOwner(normalized);
      if (!_isCurrentGeneration(generation)) return;
      _applyStateResult(
        result,
        expectedOwnerUserId: normalized,
        clearOnUnavailable: true,
      );
    });

    _inFlightOwnerSync = future;
    future.whenComplete(() {
      if (identical(_inFlightOwnerSync, future)) {
        _inFlightOwnerSync = null;
        _inFlightOwnerTarget = null;
        _hasInFlightOwnerTarget = false;
      }
    });
    return future;
  }

  /// Loads the active owner's state and permission snapshot from native
  /// storage without triggering an OS permission prompt.
  Future<MotivationalNotificationResult<MotivationalNotificationState>>
  loadSettings({bool force = false}) {
    if (_disposed) {
      return Future<
        MotivationalNotificationResult<MotivationalNotificationState>
      >.value(
        const MotivationalNotificationFailure<MotivationalNotificationState>(
          MotivationalNotificationFailureKind.unavailable,
        ),
      );
    }
    final owner = _activeOwnerUserId;
    if (owner == null) {
      return Future<
        MotivationalNotificationResult<MotivationalNotificationState>
      >.value(
        const MotivationalNotificationFailure<MotivationalNotificationState>(
          MotivationalNotificationFailureKind.invalidOwner,
        ),
      );
    }
    if (!_repository.isSupported) {
      _status = MotivationalNotificationControllerStatus.unavailable;
      _notifySafely();
      return Future<
        MotivationalNotificationResult<MotivationalNotificationState>
      >.value(
        const MotivationalNotificationFailure<MotivationalNotificationState>(
          MotivationalNotificationFailureKind.unsupportedPlatform,
        ),
      );
    }
    if (!force &&
        _status == MotivationalNotificationControllerStatus.ready &&
        _notificationState != null) {
      return Future<
        MotivationalNotificationResult<MotivationalNotificationState>
      >.value(
        MotivationalNotificationSuccess<MotivationalNotificationState>(
          _notificationState!,
        ),
      );
    }

    final generation = _ownerGeneration;
    _status = MotivationalNotificationControllerStatus.loading;
    _lastErrorKind = null;
    _lastValidationErrors = const <MotivationalSettingsValidationError>[];
    _errorMessage = null;
    _notifySafely();

    return _enqueueWithResult<MotivationalNotificationState>(() async {
      if (!_isCurrentGeneration(generation)) {
        return const MotivationalNotificationFailure<
          MotivationalNotificationState
        >(MotivationalNotificationFailureKind.ownerMismatch);
      }
      final result = await _repository.getState(ownerUserId: owner);
      if (!_isCurrentGeneration(generation)) {
        return const MotivationalNotificationFailure<
          MotivationalNotificationState
        >(MotivationalNotificationFailureKind.ownerMismatch);
      }
      _applyStateResult(
        result,
        expectedOwnerUserId: owner,
        clearOnUnavailable: true,
      );
      return result;
    });
  }

  /// Validates and saves [nextSettings] for the active owner and reconciles
  /// the native motivational notification schedule.
  Future<MotivationalNotificationResult<MotivationalNotificationState>>
  saveSettings(MotivationalNotificationSettings nextSettings) {
    if (_disposed) {
      return Future<
        MotivationalNotificationResult<MotivationalNotificationState>
      >.value(
        const MotivationalNotificationFailure<MotivationalNotificationState>(
          MotivationalNotificationFailureKind.unavailable,
        ),
      );
    }
    final owner = _activeOwnerUserId;
    if (owner == null) {
      return Future<
        MotivationalNotificationResult<MotivationalNotificationState>
      >.value(
        const MotivationalNotificationFailure<MotivationalNotificationState>(
          MotivationalNotificationFailureKind.invalidOwner,
        ),
      );
    }
    if (!_repository.isSupported) {
      _status = MotivationalNotificationControllerStatus.unavailable;
      _notifySafely();
      return Future<
        MotivationalNotificationResult<MotivationalNotificationState>
      >.value(
        const MotivationalNotificationFailure<MotivationalNotificationState>(
          MotivationalNotificationFailureKind.unsupportedPlatform,
        ),
      );
    }

    final validationErrors = nextSettings.validate();
    if (validationErrors.isNotEmpty) {
      _lastErrorKind = MotivationalNotificationFailureKind.invalidSettings;
      _lastValidationErrors = validationErrors;
      _errorMessage = _describeFailure(
        MotivationalNotificationFailureKind.invalidSettings,
        validationErrors: validationErrors,
      );
      _notifySafely();
      return Future<
        MotivationalNotificationResult<MotivationalNotificationState>
      >.value(
        MotivationalNotificationFailure<MotivationalNotificationState>(
          MotivationalNotificationFailureKind.invalidSettings,
          validationErrors: validationErrors,
          message: _errorMessage,
        ),
      );
    }

    final generation = _ownerGeneration;
    _isSaving = true;
    _lastErrorKind = null;
    _lastValidationErrors = const <MotivationalSettingsValidationError>[];
    _errorMessage = null;
    _notifySafely();

    return _enqueueWithResult<MotivationalNotificationState>(() async {
      try {
        if (!_isCurrentGeneration(generation)) {
          return const MotivationalNotificationFailure<
            MotivationalNotificationState
          >(MotivationalNotificationFailureKind.ownerMismatch);
        }
        final result = await _repository.saveSettings(
          ownerUserId: owner,
          settings: nextSettings,
        );
        if (!_isCurrentGeneration(generation)) {
          return const MotivationalNotificationFailure<
            MotivationalNotificationState
          >(MotivationalNotificationFailureKind.ownerMismatch);
        }
        final preserveReadyStatusOnError = switch (result) {
          MotivationalNotificationFailure<MotivationalNotificationState>(
            :final kind,
          ) =>
            kind == MotivationalNotificationFailureKind.invalidSettings ||
                kind == MotivationalNotificationFailureKind.invalidArguments,
          MotivationalNotificationSuccess<MotivationalNotificationState>() =>
            false,
        };
        _applyStateResult(
          result,
          expectedOwnerUserId: owner,
          clearOnUnavailable: false,
          preserveReadyStatusOnError: preserveReadyStatusOnError,
        );
        return result;
      } finally {
        if (_isCurrentGeneration(generation)) {
          _isSaving = false;
          _notifySafely();
        }
      }
    });
  }

  /// Refreshes notification permission and channel state without prompting.
  Future<
    MotivationalNotificationResult<MotivationalNotificationPermissionSnapshot>
  >
  refreshPermission() {
    if (_disposed) {
      return Future<
        MotivationalNotificationResult<
          MotivationalNotificationPermissionSnapshot
        >
      >.value(
        const MotivationalNotificationFailure<
          MotivationalNotificationPermissionSnapshot
        >(MotivationalNotificationFailureKind.unavailable),
      );
    }
    if (!_repository.isSupported) {
      return Future<
        MotivationalNotificationResult<
          MotivationalNotificationPermissionSnapshot
        >
      >.value(
        const MotivationalNotificationFailure<
          MotivationalNotificationPermissionSnapshot
        >(MotivationalNotificationFailureKind.unsupportedPlatform),
      );
    }

    final generation = _ownerGeneration;
    final owner = _activeOwnerUserId;

    return _enqueueWithResult<MotivationalNotificationPermissionSnapshot>(
      () async {
        if (!_isCurrentGeneration(generation)) {
          return const MotivationalNotificationFailure<
            MotivationalNotificationPermissionSnapshot
          >(MotivationalNotificationFailureKind.ownerMismatch);
        }
        final stateResult = await _repository.getState(ownerUserId: owner);
        if (!_isCurrentGeneration(generation)) {
          return const MotivationalNotificationFailure<
            MotivationalNotificationPermissionSnapshot
          >(MotivationalNotificationFailureKind.ownerMismatch);
        }
        switch (stateResult) {
          case MotivationalNotificationSuccess<MotivationalNotificationState>(
            value: final state,
          ):
            if (owner != null &&
                state.activeOwnerUserId != null &&
                state.activeOwnerUserId != owner) {
              return const MotivationalNotificationFailure<
                MotivationalNotificationPermissionSnapshot
              >(MotivationalNotificationFailureKind.ownerMismatch);
            }
            _permission = state.permission;
            if (owner != null && state.activeOwnerUserId == owner) {
              _notificationState = state;
              if (state.settings != null) _settings = state.settings!;
              _runtimeState = state.runtimeState;
              if (state.isSchemaSupported) {
                _status = MotivationalNotificationControllerStatus.ready;
              }
            }
            _notifySafely();
            return MotivationalNotificationSuccess<
              MotivationalNotificationPermissionSnapshot
            >(state.permission);
          case MotivationalNotificationFailure<MotivationalNotificationState>(
            kind: final kind,
            state: final embeddedState,
            validationErrors: final validationErrors,
            storeStatus: final storeStatus,
            errorCode: final errorCode,
            message: final message,
          ):
            if (embeddedState != null) {
              _permission = embeddedState.permission;
              _notifySafely();
            }
            return MotivationalNotificationFailure<
              MotivationalNotificationPermissionSnapshot
            >(
              kind,
              state: embeddedState,
              validationErrors: validationErrors,
              storeStatus: storeStatus,
              errorCode: errorCode,
              message: message,
            );
        }
      },
    );
  }

  /// Requests OS notification permission strictly in response to an explicit
  /// user action. Coalesces concurrent requests.
  Future<
    MotivationalNotificationResult<MotivationalNotificationPermissionSnapshot>
  >
  requestPermission() {
    if (_disposed) {
      return Future<
        MotivationalNotificationResult<
          MotivationalNotificationPermissionSnapshot
        >
      >.value(
        const MotivationalNotificationFailure<
          MotivationalNotificationPermissionSnapshot
        >(MotivationalNotificationFailureKind.unavailable),
      );
    }
    if (!_repository.isSupported) {
      return Future<
        MotivationalNotificationResult<
          MotivationalNotificationPermissionSnapshot
        >
      >.value(
        const MotivationalNotificationFailure<
          MotivationalNotificationPermissionSnapshot
        >(MotivationalNotificationFailureKind.unsupportedPlatform),
      );
    }
    final existing = _inFlightPermissionRequest;
    if (existing != null) return existing;

    final generation = _ownerGeneration;
    _isRequestingPermission = true;
    _notifySafely();

    final future = _repository
        .requestPermission()
        .then((result) {
          if (_isCurrentGeneration(generation)) {
            switch (result) {
              case MotivationalNotificationSuccess<
                MotivationalNotificationPermissionSnapshot
              >(
                value: final snapshot,
              ):
                _permission = snapshot;
                final currentState = _notificationState;
                if (currentState != null) {
                  _notificationState = MotivationalNotificationState(
                    ok: currentState.ok,
                    isSchemaSupported: currentState.isSchemaSupported,
                    hasActiveOwner: currentState.hasActiveOwner,
                    activeOwnerUserId: currentState.activeOwnerUserId,
                    scheduleStatus: currentState.scheduleStatus,
                    hasPendingAlarm: currentState.hasPendingAlarm,
                    planReason: currentState.planReason,
                    nextTriggerEpochMs: currentState.nextTriggerEpochMs,
                    nextTriggerDateKey: currentState.nextTriggerDateKey,
                    settings: currentState.settings,
                    runtimeState: currentState.runtimeState,
                    permission: snapshot,
                    errorCategory: currentState.errorCategory,
                  );
                }
              case MotivationalNotificationFailure<
                MotivationalNotificationPermissionSnapshot
              >(
                kind: final kind,
                message: final message,
              ):
                _lastErrorKind = kind;
                _errorMessage = _describeFailure(kind, fallback: message);
            }
          }
          return result;
        })
        .whenComplete(() {
          if (identical(_inFlightPermissionRequest, null)) return;
          _inFlightPermissionRequest = null;
          if (!_disposed) {
            _isRequestingPermission = false;
            _notifySafely();
          }
        });

    _inFlightPermissionRequest = future;
    return future;
  }

  /// Opens the Android notification settings page for FitTrack.
  Future<MotivationalNotificationResult<bool>> openNotificationSettings() {
    if (_disposed || !_repository.isSupported) {
      return Future<MotivationalNotificationResult<bool>>.value(
        const MotivationalNotificationFailure<bool>(
          MotivationalNotificationFailureKind.unsupportedPlatform,
        ),
      );
    }
    return _repository.openNotificationSettings();
  }

  /// Subscribes once to warm-start motivational notification taps and consumes
  /// any pending cold-start destination once.
  Future<void> startDestinationListening() async {
    if (_disposed || !_repository.isSupported) return;
    if (!_isDestinationListenerActive) {
      _isDestinationListenerActive = true;
      _repository.setDestinationHandler(_handleIncomingDestination);
    }
    if (!_consumedColdStartDestination) {
      _consumedColdStartDestination = true;
      await consumePendingDestination();
    }
  }

  /// Consumes any buffered native cold-start destination.
  Future<MotivationalNotificationDestination?>
  consumePendingDestination() async {
    if (_disposed || !_repository.isSupported) return null;
    final destination = await _repository.consumePendingDestination();
    if (_disposed || destination == null || !destination.isMotivation) {
      return null;
    }
    if (_pendingDestination != destination) {
      _pendingDestination = destination;
      _notifySafely();
    }
    return destination;
  }

  void _handleIncomingDestination(
    MotivationalNotificationDestination destination,
  ) {
    if (_disposed || !destination.isMotivation) return;
    if (_pendingDestination == destination) return;
    _pendingDestination = destination;
    _notifySafely();
  }

  /// Atomically returns and clears [pendingDestination] only when the
  /// authenticated owner matches [expectedOwnerUserId] (when supplied).
  MotivationalNotificationDestination? takePendingDestinationIfReady({
    String? expectedOwnerUserId,
  }) {
    final pending = _pendingDestination;
    if (pending == null || !pending.isMotivation) return null;
    if (expectedOwnerUserId != null) {
      final expectedNormalized = normalizeMotivationalNotificationOwner(
        expectedOwnerUserId,
      );
      if (expectedNormalized == null ||
          _activeOwnerUserId != expectedNormalized) {
        return null;
      }
    }
    _pendingDestination = null;
    return pending;
  }

  void clearPendingDestination() {
    if (_pendingDestination == null) return;
    _pendingDestination = null;
    _notifySafely();
  }

  /// Refreshes native state and OS permission status when the app returns to
  /// the foreground without prompting permissions.
  Future<void> handleAppResumed() {
    if (_disposed || !_repository.isSupported) {
      return Future<void>.value();
    }
    final owner = _activeOwnerUserId;
    final resumeKey = '${owner ?? 'signed_out'}:$_ownerGeneration';
    if (_inFlightResumeRefresh != null && _inFlightResumeKey == resumeKey) {
      return _inFlightResumeRefresh!;
    }
    final future = owner == null
        ? refreshPermission().then<void>((_) {})
        : loadSettings(force: true).then<void>((_) {});
    _inFlightResumeKey = resumeKey;
    _inFlightResumeRefresh = future;
    future.whenComplete(() {
      if (identical(_inFlightResumeRefresh, future)) {
        _inFlightResumeRefresh = null;
        _inFlightResumeKey = null;
      }
    });
    return future;
  }

  void _applySignOutResult(
    MotivationalNotificationResult<MotivationalNotificationState> result,
  ) {
    _notificationState = null;
    _settings = const MotivationalNotificationSettings.defaults();
    _runtimeState = const MotivationalNotificationRuntimeState.empty();
    _pendingDestination = null;
    _isSaving = false;
    _isRequestingPermission = false;

    switch (result) {
      case MotivationalNotificationSuccess<MotivationalNotificationState>(
        value: final state,
      ):
        _permission = state.permission;
        _lastErrorKind = null;
        _lastValidationErrors = const <MotivationalSettingsValidationError>[];
        _errorMessage = null;
        _hasSettledSignedOut = true;
        _status = MotivationalNotificationControllerStatus.ready;
      case MotivationalNotificationFailure<MotivationalNotificationState>(
        kind: final kind,
        state: final embeddedState,
        message: final message,
      ):
        _permission =
            embeddedState?.permission ??
            const MotivationalNotificationPermissionSnapshot.unavailable();
        _lastErrorKind = kind;
        _lastValidationErrors = const <MotivationalSettingsValidationError>[];
        _errorMessage = _describeFailure(kind, fallback: message);
        _hasSettledSignedOut =
            kind == MotivationalNotificationFailureKind.unsupportedPlatform;
        _status =
            kind == MotivationalNotificationFailureKind.unsupportedPlatform ||
                kind == MotivationalNotificationFailureKind.unavailable
            ? MotivationalNotificationControllerStatus.unavailable
            : MotivationalNotificationControllerStatus.error;
    }
    _notifySafely();
  }

  void _applyStateResult(
    MotivationalNotificationResult<MotivationalNotificationState> result, {
    required String expectedOwnerUserId,
    required bool clearOnUnavailable,
    bool preserveReadyStatusOnError = false,
  }) {
    switch (result) {
      case MotivationalNotificationSuccess<MotivationalNotificationState>(
        value: final state,
      ):
        if (state.activeOwnerUserId != null &&
            state.activeOwnerUserId != expectedOwnerUserId) {
          _lastErrorKind = MotivationalNotificationFailureKind.ownerMismatch;
          _errorMessage = _describeFailure(
            MotivationalNotificationFailureKind.ownerMismatch,
          );
          _status = MotivationalNotificationControllerStatus.error;
          _notifySafely();
          return;
        }
        _notificationState = state;
        _permission = state.permission;
        _runtimeState = state.runtimeState;
        _settings =
            state.settings ?? const MotivationalNotificationSettings.defaults();
        _lastErrorKind = null;
        _lastValidationErrors = const <MotivationalSettingsValidationError>[];
        _errorMessage = null;
        _status = state.isSchemaSupported
            ? MotivationalNotificationControllerStatus.ready
            : MotivationalNotificationControllerStatus.error;
        _notifySafely();
      case MotivationalNotificationFailure<MotivationalNotificationState>(
        kind: final kind,
        state: final embeddedState,
        validationErrors: final validationErrors,
        message: final message,
      ):
        if (embeddedState != null &&
            (embeddedState.activeOwnerUserId == null ||
                embeddedState.activeOwnerUserId == expectedOwnerUserId)) {
          _notificationState = embeddedState;
          _permission = embeddedState.permission;
          _runtimeState = embeddedState.runtimeState;
          if (embeddedState.settings != null) {
            _settings = embeddedState.settings!;
          }
        } else if (clearOnUnavailable &&
            (kind == MotivationalNotificationFailureKind.unsupportedPlatform ||
                kind == MotivationalNotificationFailureKind.unavailable)) {
          _notificationState = null;
          _permission =
              const MotivationalNotificationPermissionSnapshot.unavailable();
        }
        _lastErrorKind = kind;
        _lastValidationErrors = validationErrors;
        _errorMessage = _describeFailure(
          kind,
          validationErrors: validationErrors,
          fallback: message,
        );
        if (!preserveReadyStatusOnError) {
          _status =
              kind == MotivationalNotificationFailureKind.unsupportedPlatform ||
                  kind == MotivationalNotificationFailureKind.unavailable
              ? MotivationalNotificationControllerStatus.unavailable
              : MotivationalNotificationControllerStatus.error;
        }
        _notifySafely();
    }
  }

  Future<void> _enqueue(Future<void> Function() task) {
    final previous = _operationQueue;
    final completer = Completer<void>();
    _operationQueue = completer.future;

    () async {
      try {
        if (previous != null) {
          await previous.catchError((_) {});
        }
        if (!_disposed) {
          await task();
        }
      } finally {
        if (!completer.isCompleted) completer.complete();
        if (identical(_operationQueue, completer.future)) {
          _operationQueue = null;
        }
      }
    }();

    return completer.future;
  }

  Future<MotivationalNotificationResult<T>> _enqueueWithResult<T>(
    Future<MotivationalNotificationResult<T>> Function() task,
  ) {
    final completer = Completer<MotivationalNotificationResult<T>>();
    unawaited(
      _enqueue(() async {
        try {
          completer.complete(await task());
        } catch (error) {
          completer.complete(
            MotivationalNotificationFailure<T>(
              MotivationalNotificationFailureKind.unexpected,
              message: error.toString(),
            ),
          );
        }
      }).then((_) {
        if (!completer.isCompleted) {
          completer.complete(
            MotivationalNotificationFailure<T>(
              MotivationalNotificationFailureKind.unavailable,
            ),
          );
        }
      }),
    );
    return completer.future;
  }

  bool _isCurrentGeneration(int generation) =>
      !_disposed && generation == _ownerGeneration;

  void _notifySafely() {
    if (_disposed) return;
    notifyListeners();
  }

  String _describeFailure(
    MotivationalNotificationFailureKind kind, {
    List<MotivationalSettingsValidationError> validationErrors =
        const <MotivationalSettingsValidationError>[],
    String? fallback,
  }) => switch (kind) {
    MotivationalNotificationFailureKind.unsupportedPlatform =>
      'Motivational notifications are only available on Android.',
    MotivationalNotificationFailureKind.unavailable =>
      'Motivational notifications are currently unavailable.',
    MotivationalNotificationFailureKind.invalidOwner =>
      'Sign in again to manage motivational notifications.',
    MotivationalNotificationFailureKind.ownerMismatch =>
      'Account changed before motivational notifications finished updating.',
    MotivationalNotificationFailureKind.invalidSettings =>
      validationErrors.isEmpty
          ? 'Please review your motivational notification settings.'
          : 'Some motivational notification settings are out of range.',
    MotivationalNotificationFailureKind.invalidArguments =>
      'Unable to apply those motivational notification settings.',
    MotivationalNotificationFailureKind.schedulingFailed =>
      'Unable to schedule motivational notifications right now.',
    MotivationalNotificationFailureKind.storageError =>
      'Unable to save motivational notification settings right now.',
    MotivationalNotificationFailureKind.unexpected =>
      fallback ?? 'Something went wrong updating motivational notifications.',
  };

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _ownerGeneration++;
    _authController?.removeListener(_handleAuthSessionChanged);
    _authController = null;
    if (_isDestinationListenerActive) {
      _repository.setDestinationHandler(null);
      _isDestinationListenerActive = false;
    }
    _settingsPageOpenCount = 0;
    super.dispose();
  }
}
