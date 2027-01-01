import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../auth/domain/auth_session.dart';
import '../../auth/domain/auth_session_controller.dart';
import '../domain/meal_entry.dart';
import '../domain/nutrition_reminder_repository.dart';
import '../domain/nutrition_reminder_settings.dart';

enum NutritionReminderControllerStatus {
  initial,
  loading,
  ready,
  unavailable,
  error,
}

/// Lifecycle-aware coordinator managing Nutrition Meal Reminder state,
/// authenticated-owner isolation, native scheduling synchronization,
/// notification permissions, and notification tap navigation.
///
/// Native owner-scoped SharedPreferences remain the single authoritative copy
/// of reminder preferences. State updates only after native operations succeed.
class NutritionReminderController extends ChangeNotifier {
  NutritionReminderController({required this._repository});

  final NutritionReminderRepository _repository;

  NutritionReminderControllerStatus _status =
      NutritionReminderControllerStatus.initial;
  String? _activeOwnerUserId;
  NutritionReminderState? _reminderState;
  NutritionReminderSettings _settings = NutritionReminderSettings.defaults();
  NutritionNotificationPermissionSnapshot _permission =
      const NutritionNotificationPermissionSnapshot.unavailable();
  NutritionReminderFailureKind? _lastErrorKind;
  NutritionReminderValidationError? _lastValidationError;
  MealType? _lastErrorMealType;
  String? _errorMessage;

  bool _isSaving = false;
  bool _isRequestingPermission = false;
  bool _hasSettledSignedOut = false;
  bool _disposed = false;
  bool _isDestinationListenerActive = false;
  bool _consumedColdStartDestination = false;
  NutritionNotificationDestination? _pendingDestination;

  int _ownerGeneration = 0;
  Future<void>? _operationQueue;
  Future<void>? _inFlightOwnerSync;
  String? _inFlightOwnerTarget;
  bool _hasInFlightOwnerTarget = false;
  Future<void>? _inFlightResumeRefresh;
  Future<NutritionReminderResult<NutritionNotificationPermissionSnapshot>>?
  _inFlightPermissionRequest;

  AuthSessionController? _authController;

  NutritionReminderControllerStatus get status => _status;
  String? get activeOwnerUserId => _activeOwnerUserId;
  NutritionReminderState? get reminderState => _reminderState;
  NutritionReminderSettings get settings => _settings;
  NutritionNotificationPermissionSnapshot get permission => _permission;
  NutritionScheduleSyncStatus? get scheduleStatus =>
      _reminderState?.scheduleStatus;
  bool get hasAnyPendingAlarm => _reminderState?.hasAnyPendingAlarm ?? false;
  NutritionMealReminderState? mealStateFor(MealType mealType) =>
      _reminderState?.mealStateFor(mealType);

  NutritionReminderFailureKind? get lastErrorKind => _lastErrorKind;
  NutritionReminderValidationError? get lastValidationError =>
      _lastValidationError;
  MealType? get lastErrorMealType => _lastErrorMealType;
  String? get errorMessage => _errorMessage;

  bool get isSaving => _isSaving;
  bool get isRequestingPermission => _isRequestingPermission;
  bool get isBusy =>
      _status == NutritionReminderControllerStatus.loading ||
      _isSaving ||
      _isRequestingPermission;
  NutritionNotificationDestination? get pendingDestination =>
      _pendingDestination;
  bool get isDisposed => _disposed;

  /// Binds to [authController] so initial session restoration, sign-in,
  /// account switching, and sign-out activate/clear the native owner store.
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
      // Temporary auth restoration/stream errors must not clear the active
      // owner or cancel locally scheduled meal reminders.
      return;
    }
    final nextOwner = auth.status == AuthSessionStatus.authenticated
        ? normalizeNutritionReminderOwner(auth.userId)
        : null;
    unawaited(syncOwner(nextOwner));
  }

  /// Synchronizes the native active owner account.
  ///
  /// Uses only a canonical lowercase UUID. Coalesces duplicate calls for the
  /// same target owner so unnecessary rebuilds or repeated auth events do not
  /// trigger redundant native activations.
  Future<void> syncOwner(String? ownerUserId) {
    if (_disposed) return Future<void>.value();
    final nextOwner = normalizeNutritionReminderOwner(ownerUserId);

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

      _ownerGeneration++;
      _inFlightResumeRefresh = null;
      _hasSettledSignedOut = true;
      _resetOwnerScopedState(
        nextOwner: null,
        nextStatus: NutritionReminderControllerStatus.ready,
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
          final result = await _safeSignOut();
          if (_disposed || generation != _ownerGeneration) return;
          switch (result) {
            case NutritionReminderSuccess<NutritionReminderState>(:final value):
              _reminderState = value;
              _settings = NutritionReminderSettings.defaults();
              _permission = value.permission;
              _status = value.isSchemaSupported
                  ? NutritionReminderControllerStatus.ready
                  : NutritionReminderControllerStatus.unavailable;
              _clearError();
              _notifySafely();
            case NutritionReminderFailure<NutritionReminderState>(
              :final kind,
              :final message,
            ):
              if (kind == NutritionReminderFailureKind.unsupportedPlatform ||
                  kind == NutritionReminderFailureKind.unavailable) {
                _status = NutritionReminderControllerStatus.unavailable;
                _permission =
                    const NutritionNotificationPermissionSnapshot.unavailable();
                _clearError();
              } else {
                _status = NutritionReminderControllerStatus.error;
                _setError(kind, message: message);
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
    if (_activeOwnerUserId == nextOwner &&
        _status == NutritionReminderControllerStatus.ready &&
        _reminderState != null) {
      return Future<void>.value();
    }

    final wasSignedOut = _hasSettledSignedOut;
    final previousOwner = _activeOwnerUserId;
    _hasSettledSignedOut = false;
    final ownerChanged = previousOwner != nextOwner;
    if (ownerChanged) {
      _ownerGeneration++;
      _inFlightResumeRefresh = null;
      _resetOwnerScopedState(
        nextOwner: nextOwner,
        nextStatus: NutritionReminderControllerStatus.loading,
        preservePendingDestination: previousOwner == null && !wasSignedOut,
      );
    } else if (_status == NutritionReminderControllerStatus.initial ||
        _reminderState == null) {
      _status = NutritionReminderControllerStatus.loading;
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
        final result = await _safeActivateOwner(nextOwner);
        if (_disposed ||
            generation != _ownerGeneration ||
            _activeOwnerUserId != nextOwner) {
          return;
        }
        _applyStateResult(result, expectedOwner: nextOwner);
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

  /// Refreshes native permission status and reminder state on app resume
  /// without prompting for permissions or writing preferences.
  Future<void> handleAppResumed() {
    if (_disposed) return Future<void>.value();
    final existing = _inFlightResumeRefresh;
    if (existing != null) return existing;

    final owner = _activeOwnerUserId;
    final generation = _ownerGeneration;
    final completer = Completer<void>();
    final future = completer.future;
    _inFlightResumeRefresh = future;

    _enqueue(() async {
      try {
        if (_disposed ||
            generation != _ownerGeneration ||
            _activeOwnerUserId != owner) {
          return;
        }
        if (owner == null) {
          await _refreshPermissionLocked(
            expectedOwner: null,
            generation: generation,
          );
          return;
        }
        final result = await _safeGetSettings(ownerUserId: owner);
        if (_disposed ||
            generation != _ownerGeneration ||
            _activeOwnerUserId != owner) {
          return;
        }
        _applyStateResult(result, expectedOwner: owner);
        if (result is NutritionReminderFailure<NutritionReminderState> &&
            result.state == null &&
            result.kind != NutritionReminderFailureKind.unsupportedPlatform &&
            result.kind != NutritionReminderFailureKind.unavailable) {
          await _refreshPermissionLocked(
            expectedOwner: owner,
            generation: generation,
          );
        }
        _notifySafely();
      } finally {
        if (identical(_inFlightResumeRefresh, future)) {
          _inFlightResumeRefresh = null;
        }
        if (!completer.isCompleted) {
          completer.complete();
        }
      }
    });

    return future;
  }

  /// Loads the active owner's authoritative reminder state from native storage.
  Future<NutritionReminderResult<NutritionReminderState>> loadSettings() {
    if (_disposed) {
      return _completedUnavailableState();
    }
    final owner = _activeOwnerUserId;
    if (owner == null) {
      return _completedFailureState(NutritionReminderFailureKind.invalidOwner);
    }

    final generation = _ownerGeneration;
    final completer =
        Completer<NutritionReminderResult<NutritionReminderState>>();

    _enqueue(() async {
      try {
        if (_disposed ||
            generation != _ownerGeneration ||
            _activeOwnerUserId != owner) {
          completer.complete(
            const NutritionReminderFailure<NutritionReminderState>(
              NutritionReminderFailureKind.ownerMismatch,
            ),
          );
          return;
        }
        if (!_isOwnerActiveNatively(owner)) {
          final activateResult = await _safeActivateOwner(owner);
          if (_disposed ||
              generation != _ownerGeneration ||
              _activeOwnerUserId != owner) {
            completer.complete(
              const NutritionReminderFailure<NutritionReminderState>(
                NutritionReminderFailureKind.ownerMismatch,
              ),
            );
            return;
          }
          _applyStateResult(activateResult, expectedOwner: owner);
          _notifySafely();
          completer.complete(activateResult);
          return;
        }
        final result = await _safeGetSettings(ownerUserId: owner);
        if (_disposed ||
            generation != _ownerGeneration ||
            _activeOwnerUserId != owner) {
          completer.complete(
            const NutritionReminderFailure<NutritionReminderState>(
              NutritionReminderFailureKind.ownerMismatch,
            ),
          );
          return;
        }
        _applyStateResult(result, expectedOwner: owner);
        _notifySafely();
        completer.complete(result);
      } finally {
        if (!completer.isCompleted) {
          completer.complete(
            const NutritionReminderFailure<NutritionReminderState>(
              NutritionReminderFailureKind.unexpected,
            ),
          );
        }
      }
    });

    return completer.future;
  }

  /// Persists all four meal reminder configs and the master switch for the
  /// active owner. UI state updates strictly from the native response.
  Future<NutritionReminderResult<NutritionReminderState>> saveSettings(
    NutritionReminderSettings nextSettings,
  ) => _runOwnerMutation(
    action: (owner) =>
        _safeSaveSettings(ownerUserId: owner, settings: nextSettings),
  );

  /// Updates only the master switch while preserving all individual meal
  /// preferences on the native side.
  Future<NutritionReminderResult<NutritionReminderState>> setMasterEnabled(
    bool masterEnabled,
  ) => _runOwnerMutation(
    action: (owner) =>
        _safeSetMasterEnabled(ownerUserId: owner, masterEnabled: masterEnabled),
  );

  /// Updates a single meal's enabled flag and/or reminder time for the active
  /// owner without touching the master switch or other three meals.
  Future<NutritionReminderResult<NutritionReminderState>> updateMealConfig({
    required MealType mealType,
    required bool enabled,
    required int minuteOfDay,
  }) {
    final validationError = NutritionMealReminderConfig.validate(
      mealType: mealType,
      minuteOfDay: minuteOfDay,
    );
    if (validationError != null) {
      final failure = NutritionReminderFailure<NutritionReminderState>(
        NutritionReminderFailureKind.invalidSettings,
        validationError: validationError,
        mealType: mealType,
        message: NutritionMealReminderConfig.messageForError(
          validationError,
          mealType: mealType,
        ),
      );
      _setError(
        failure.kind,
        validationError: failure.validationError,
        mealType: mealType,
        message: failure.message,
      );
      _notifySafely();
      return Future<NutritionReminderResult<NutritionReminderState>>.value(
        failure,
      );
    }
    return _runOwnerMutation(
      action: (owner) => _safeUpdateMealConfig(
        ownerUserId: owner,
        mealType: mealType,
        enabled: enabled,
        minuteOfDay: minuteOfDay,
      ),
    );
  }

  /// Reads the current native notification permission and channel status without
  /// triggering an OS permission prompt.
  Future<NutritionReminderResult<NutritionNotificationPermissionSnapshot>>
  refreshPermission() {
    if (_disposed) {
      return Future<
        NutritionReminderResult<NutritionNotificationPermissionSnapshot>
      >.value(
        const NutritionReminderFailure<NutritionNotificationPermissionSnapshot>(
          NutritionReminderFailureKind.unavailable,
        ),
      );
    }
    final owner = _activeOwnerUserId;
    final generation = _ownerGeneration;
    final completer =
        Completer<
          NutritionReminderResult<NutritionNotificationPermissionSnapshot>
        >();

    _enqueue(() async {
      try {
        final result = await _refreshPermissionLocked(
          expectedOwner: owner,
          generation: generation,
        );
        completer.complete(result);
      } finally {
        if (!completer.isCompleted) {
          completer.complete(
            const NutritionReminderFailure<
              NutritionNotificationPermissionSnapshot
            >(NutritionReminderFailureKind.unexpected),
          );
        }
      }
    });

    return completer.future;
  }

  /// Requests OS notification permission strictly from an explicit user action.
  /// Never called automatically at startup.
  Future<NutritionReminderResult<NutritionNotificationPermissionSnapshot>>
  requestPermission() {
    if (_disposed) {
      return Future<
        NutritionReminderResult<NutritionNotificationPermissionSnapshot>
      >.value(
        const NutritionReminderFailure<NutritionNotificationPermissionSnapshot>(
          NutritionReminderFailureKind.unavailable,
        ),
      );
    }
    final existing = _inFlightPermissionRequest;
    if (existing != null) return existing;

    final completer =
        Completer<
          NutritionReminderResult<NutritionNotificationPermissionSnapshot>
        >();
    final future = completer.future;
    _inFlightPermissionRequest = future;
    _isRequestingPermission = true;
    _notifySafely();

    final owner = _activeOwnerUserId;
    final generation = _ownerGeneration;

    _enqueue(() async {
      try {
        final result = await _safeRequestPermission();
        if (_disposed || generation != _ownerGeneration) {
          completer.complete(result);
          return;
        }
        if (result case NutritionReminderSuccess<
          NutritionNotificationPermissionSnapshot
        >(
          :final value,
        )) {
          _permission = value;
          if (owner != null &&
              _activeOwnerUserId == owner &&
              _settings.masterEnabled &&
              value.canShowNotification) {
            final synced = await _safeActivateOwner(owner);
            if (!_disposed &&
                generation == _ownerGeneration &&
                _activeOwnerUserId == owner) {
              _applyStateResult(synced, expectedOwner: owner);
              if (synced is NutritionReminderFailure<NutritionReminderState> &&
                  synced.state == null) {
                _permission = value;
              }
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
            const NutritionReminderFailure<
              NutritionNotificationPermissionSnapshot
            >(NutritionReminderFailureKind.unexpected),
          );
        }
      }
    });

    return future;
  }

  Future<NutritionReminderResult<bool>> openNotificationSettings() async {
    if (_disposed) {
      return const NutritionReminderFailure<bool>(
        NutritionReminderFailureKind.unavailable,
      );
    }
    try {
      return await _repository.openNotificationSettings();
    } on Object {
      return const NutritionReminderFailure<bool>(
        NutritionReminderFailureKind.unexpected,
      );
    }
  }

  /// Registers the warm-start `onOpenDestination` handler and checks once for
  /// a pending cold-start nutrition notification tap without prompting.
  Future<void> startDestinationListening() async {
    if (_disposed || _isDestinationListenerActive) return;
    _isDestinationListenerActive = true;
    _repository.setDestinationHandler(_handleNativeDestination);
    if (_consumedColdStartDestination) return;
    _consumedColdStartDestination = true;
    try {
      final initial = await _repository.consumePendingDestination();
      if (_disposed || initial == null) return;
      _handleNativeDestination(initial);
    } on Object {
      // Destination consumption failures must never disrupt app startup.
    }
  }

  void _handleNativeDestination(NutritionNotificationDestination destination) {
    if (_disposed || !destination.isNutrition) return;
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
    if (_pendingDestination == destination) return;
    _pendingDestination = destination;
    _notifySafely();
  }

  /// Consumes and clears the buffered nutrition notification destination only
  /// when an active authenticated owner matches [expectedOwnerUserId].
  NutritionNotificationDestination? takePendingDestinationIfReady({
    String? expectedOwnerUserId,
  }) {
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

  void clearError() {
    if (_lastErrorKind == null &&
        _lastValidationError == null &&
        _lastErrorMealType == null &&
        _errorMessage == null) {
      return;
    }
    _clearError();
    if (_status == NutritionReminderControllerStatus.error &&
        _reminderState != null) {
      _status = _reminderState!.isSchemaSupported
          ? NutritionReminderControllerStatus.ready
          : NutritionReminderControllerStatus.unavailable;
    }
    _notifySafely();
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

  Future<NutritionReminderResult<NutritionReminderState>> _runOwnerMutation({
    required Future<NutritionReminderResult<NutritionReminderState>> Function(
      String ownerUserId,
    )
    action,
  }) {
    if (_disposed) {
      return _completedUnavailableState();
    }
    final owner = _activeOwnerUserId;
    if (owner == null) {
      return _completedFailureState(NutritionReminderFailureKind.invalidOwner);
    }

    final generation = _ownerGeneration;
    final completer =
        Completer<NutritionReminderResult<NutritionReminderState>>();

    _isSaving = true;
    _clearError();
    _notifySafely();

    _enqueue(() async {
      try {
        if (_disposed ||
            generation != _ownerGeneration ||
            _activeOwnerUserId != owner) {
          completer.complete(
            const NutritionReminderFailure<NutritionReminderState>(
              NutritionReminderFailureKind.ownerMismatch,
            ),
          );
          return;
        }

        // Guard against the Prompt 3 edge case: ensure this owner is activated
        // in native storage before performing any settings mutation.
        if (!_isOwnerActiveNatively(owner)) {
          final activateResult = await _safeActivateOwner(owner);
          if (_disposed ||
              generation != _ownerGeneration ||
              _activeOwnerUserId != owner) {
            completer.complete(
              const NutritionReminderFailure<NutritionReminderState>(
                NutritionReminderFailureKind.ownerMismatch,
              ),
            );
            return;
          }
          if (activateResult
              is NutritionReminderFailure<NutritionReminderState>) {
            _applyStateResult(activateResult, expectedOwner: owner);
            completer.complete(activateResult);
            return;
          }
          if (activateResult
              is NutritionReminderSuccess<NutritionReminderState>) {
            _applyReminderState(activateResult.value, expectedOwner: owner);
          }
        }

        final result = await action(owner);
        if (_disposed ||
            generation != _ownerGeneration ||
            _activeOwnerUserId != owner) {
          completer.complete(
            const NutritionReminderFailure<NutritionReminderState>(
              NutritionReminderFailureKind.ownerMismatch,
            ),
          );
          return;
        }
        _applyStateResult(result, expectedOwner: owner);
        completer.complete(result);
      } finally {
        if (!_disposed && generation == _ownerGeneration) {
          _isSaving = false;
          _notifySafely();
        }
        if (!completer.isCompleted) {
          completer.complete(
            const NutritionReminderFailure<NutritionReminderState>(
              NutritionReminderFailureKind.unexpected,
            ),
          );
        }
      }
    });

    return completer.future;
  }

  bool _isOwnerActiveNatively(String owner) {
    final state = _reminderState;
    return state != null &&
        state.isSchemaSupported &&
        state.hasActiveOwner &&
        _sameOwner(state.activeOwnerUserId, owner);
  }

  void _applyStateResult(
    NutritionReminderResult<NutritionReminderState> result, {
    required String expectedOwner,
  }) {
    switch (result) {
      case NutritionReminderSuccess<NutritionReminderState>(:final value):
        if (value.activeOwnerUserId != null &&
            !_sameOwner(value.activeOwnerUserId, expectedOwner)) {
          _reminderState = null;
          _status = NutritionReminderControllerStatus.error;
          _setError(NutritionReminderFailureKind.ownerMismatch);
          return;
        }
        _applyReminderState(value, expectedOwner: expectedOwner);
        if (!value.isSchemaSupported) {
          _status = NutritionReminderControllerStatus.unavailable;
          _setError(NutritionReminderFailureKind.storageError);
          return;
        }
        _status = NutritionReminderControllerStatus.ready;
        _clearError();
      case NutritionReminderFailure<NutritionReminderState>(
        :final kind,
        :final state,
        :final validationError,
        :final mealType,
        :final message,
      ):
        if (state != null) {
          _applyReminderState(state, expectedOwner: expectedOwner);
        }
        if (kind == NutritionReminderFailureKind.unsupportedPlatform ||
            kind == NutritionReminderFailureKind.unavailable) {
          _status = NutritionReminderControllerStatus.unavailable;
          _permission =
              const NutritionNotificationPermissionSnapshot.unavailable();
          _setError(kind, validationError: validationError, mealType: mealType);
        } else {
          _status = NutritionReminderControllerStatus.error;
          _setError(
            kind,
            validationError: validationError,
            mealType: mealType,
            message: message,
          );
        }
    }
  }

  void _applyReminderState(
    NutritionReminderState value, {
    required String expectedOwner,
  }) {
    if (value.activeOwnerUserId != null &&
        !_sameOwner(value.activeOwnerUserId, expectedOwner)) {
      return;
    }
    _reminderState = value;
    if (value.settings != null) {
      _settings = value.settings!;
    }
    _permission = value.permission;
  }

  Future<NutritionReminderResult<NutritionNotificationPermissionSnapshot>>
  _refreshPermissionLocked({
    required String? expectedOwner,
    required int generation,
  }) async {
    final result = await _safeGetPermissionStatus();
    if (_disposed ||
        generation != _ownerGeneration ||
        _activeOwnerUserId != expectedOwner) {
      return result;
    }
    switch (result) {
      case NutritionReminderSuccess<NutritionNotificationPermissionSnapshot>(
        :final value,
      ):
        if (_permission != value) {
          _permission = value;
          _notifySafely();
        }
      case NutritionReminderFailure<NutritionNotificationPermissionSnapshot>(
        :final kind,
      ):
        if (kind == NutritionReminderFailureKind.unsupportedPlatform ||
            kind == NutritionReminderFailureKind.unavailable) {
          const unavailable =
              NutritionNotificationPermissionSnapshot.unavailable();
          if (_permission != unavailable) {
            _permission = unavailable;
            _notifySafely();
          }
        }
    }
    return result;
  }

  void _resetOwnerScopedState({
    required String? nextOwner,
    required NutritionReminderControllerStatus nextStatus,
    required bool preservePendingDestination,
  }) {
    _activeOwnerUserId = nextOwner;
    _reminderState = null;
    _settings = NutritionReminderSettings.defaults();
    _permission = const NutritionNotificationPermissionSnapshot.unavailable();
    _status = nextStatus;
    _isSaving = false;
    _clearError();
    if (!preservePendingDestination) {
      _pendingDestination = null;
    }
    _notifySafely();
  }

  void _setError(
    NutritionReminderFailureKind kind, {
    NutritionReminderValidationError? validationError,
    MealType? mealType,
    String? message,
  }) {
    _lastErrorKind = kind;
    _lastValidationError = validationError;
    _lastErrorMealType = mealType;
    _errorMessage = kind == NutritionReminderFailureKind.unsupportedPlatform
        ? null
        : (message != null && message.trim().isNotEmpty
              ? message.trim()
              : _defaultMessageForFailure(
                  kind,
                  validationError: validationError,
                  mealType: mealType,
                ));
  }

  void _clearError() {
    _lastErrorKind = null;
    _lastValidationError = null;
    _lastErrorMealType = null;
    _errorMessage = null;
  }

  static String _defaultMessageForFailure(
    NutritionReminderFailureKind kind, {
    NutritionReminderValidationError? validationError,
    MealType? mealType,
  }) {
    if (validationError != null) {
      return NutritionMealReminderConfig.messageForError(
        validationError,
        mealType: mealType,
      );
    }
    return switch (kind) {
      NutritionReminderFailureKind.unsupportedPlatform =>
        'Meal reminders are supported on Android only.',
      NutritionReminderFailureKind.unavailable =>
        'Meal reminders are currently unavailable.',
      NutritionReminderFailureKind.invalidOwner =>
        'Sign in to manage meal reminders.',
      NutritionReminderFailureKind.ownerMismatch =>
        'The signed-in account changed. Please try again.',
      NutritionReminderFailureKind.invalidMealType =>
        'Select a valid meal reminder.',
      NutritionReminderFailureKind.invalidSettings =>
        'Check your meal reminder times and try again.',
      NutritionReminderFailureKind.invalidArguments =>
        'Meal reminder settings could not be verified.',
      NutritionReminderFailureKind.schedulingFailed => 'Your settings were saved, but one or more reminders could not be scheduled.',
      NutritionReminderFailureKind.storageError =>
        'Meal reminder settings could not be saved on this device.',
      NutritionReminderFailureKind.unexpected =>
        'Unable to update meal reminders right now.',
    };
  }

  Future<NutritionReminderResult<NutritionReminderState>>
  _completedUnavailableState() =>
      Future<NutritionReminderResult<NutritionReminderState>>.value(
        const NutritionReminderFailure<NutritionReminderState>(
          NutritionReminderFailureKind.unavailable,
        ),
      );

  Future<NutritionReminderResult<NutritionReminderState>>
  _completedFailureState(NutritionReminderFailureKind kind) =>
      Future<NutritionReminderResult<NutritionReminderState>>.value(
        NutritionReminderFailure<NutritionReminderState>(kind),
      );

  Future<void> _enqueue(Future<void> Function() task) {
    final previous = _operationQueue;
    final completer = Completer<void>();
    final next = completer.future;
    _operationQueue = next;
    () async {
      try {
        if (previous != null) {
          await previous;
        }
        await task();
      } on Object {
        // Individual handlers record typed failures; queue must stay alive.
      } finally {
        if (identical(_operationQueue, next)) {
          _operationQueue = null;
        }
        if (!completer.isCompleted) {
          completer.complete();
        }
      }
    }();
    return next;
  }

  Future<NutritionReminderResult<NutritionReminderState>> _safeActivateOwner(
    String owner,
  ) async {
    try {
      return await _repository.activateOwner(owner);
    } on Object {
      return const NutritionReminderFailure<NutritionReminderState>(
        NutritionReminderFailureKind.unexpected,
      );
    }
  }

  Future<NutritionReminderResult<NutritionReminderState>> _safeGetSettings({
    String? ownerUserId,
  }) async {
    try {
      return await _repository.getSettings(ownerUserId: ownerUserId);
    } on Object {
      return const NutritionReminderFailure<NutritionReminderState>(
        NutritionReminderFailureKind.unexpected,
      );
    }
  }

  Future<NutritionReminderResult<NutritionReminderState>> _safeSaveSettings({
    required String ownerUserId,
    required NutritionReminderSettings settings,
  }) async {
    try {
      return await _repository.saveSettings(
        ownerUserId: ownerUserId,
        settings: settings,
      );
    } on Object {
      return const NutritionReminderFailure<NutritionReminderState>(
        NutritionReminderFailureKind.unexpected,
      );
    }
  }

  Future<NutritionReminderResult<NutritionReminderState>>
  _safeSetMasterEnabled({
    required String ownerUserId,
    required bool masterEnabled,
  }) async {
    try {
      return await _repository.setMasterEnabled(
        ownerUserId: ownerUserId,
        masterEnabled: masterEnabled,
      );
    } on Object {
      return const NutritionReminderFailure<NutritionReminderState>(
        NutritionReminderFailureKind.unexpected,
      );
    }
  }

  Future<NutritionReminderResult<NutritionReminderState>>
  _safeUpdateMealConfig({
    required String ownerUserId,
    required MealType mealType,
    required bool enabled,
    required int minuteOfDay,
  }) async {
    try {
      return await _repository.updateMealConfig(
        ownerUserId: ownerUserId,
        mealType: mealType,
        enabled: enabled,
        minuteOfDay: minuteOfDay,
      );
    } on Object {
      return const NutritionReminderFailure<NutritionReminderState>(
        NutritionReminderFailureKind.unexpected,
      );
    }
  }

  Future<NutritionReminderResult<NutritionReminderState>> _safeSignOut() async {
    try {
      return await _repository.signOut();
    } on Object {
      return const NutritionReminderFailure<NutritionReminderState>(
        NutritionReminderFailureKind.unexpected,
      );
    }
  }

  Future<NutritionReminderResult<NutritionNotificationPermissionSnapshot>>
  _safeGetPermissionStatus() async {
    try {
      return await _repository.getNotificationPermissionStatus();
    } on Object {
      return const NutritionReminderFailure<
        NutritionNotificationPermissionSnapshot
      >(NutritionReminderFailureKind.unexpected);
    }
  }

  Future<NutritionReminderResult<NutritionNotificationPermissionSnapshot>>
  _safeRequestPermission() async {
    try {
      return await _repository.requestNotificationPermission();
    } on Object {
      return const NutritionReminderFailure<
        NutritionNotificationPermissionSnapshot
      >(NutritionReminderFailureKind.unexpected);
    }
  }

  static bool _sameOwner(String? a, String? b) {
    final normA = normalizeNutritionReminderOwner(a);
    final normB = normalizeNutritionReminderOwner(b);
    return normA != null && normA == normB;
  }

  void _notifySafely() {
    if (_disposed) return;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _authController?.removeListener(_handleAuthSessionChanged);
    _authController = null;
    if (_isDestinationListenerActive) {
      _isDestinationListenerActive = false;
      _repository.setDestinationHandler(null);
    }
    super.dispose();
  }
}
