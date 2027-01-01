import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../domain/workout_reminder_repository.dart';
import '../domain/workout_reminder_settings.dart';

/// MethodChannel implementation of [WorkoutReminderRepository] backed by native
/// Android `WorkoutReminderChannelHandler`.
///
/// Uses the dedicated channel [methodChannelName]
/// (`com.example.fittrack/workout_reminder`) without touching Steps, Hydration,
/// or Nutrition channels. Never auto-prompts OS notification permissions.
class MethodChannelWorkoutReminderService implements WorkoutReminderRepository {
  MethodChannelWorkoutReminderService({
    MethodChannel? methodChannel,
    this._isAndroidOverride,
  }) : _methodChannel = methodChannel ?? const MethodChannel(methodChannelName);

  static const String methodChannelName =
      'com.example.fittrack/workout_reminder';

  static const String methodActivateOwner = 'activateOwner';
  static const String methodSignOut = 'signOut';
  static const String methodGetSettings = 'getSettings';
  static const String methodSaveSettings = 'saveSettings';
  static const String methodSetMasterEnabled = 'setMasterEnabled';
  static const String methodSyncWeekdaySchedule = 'syncWeekdaySchedule';
  static const String methodSyncCompletionSnapshot = 'syncCompletionSnapshot';
  static const String methodCancelPendingReminders = 'cancelPendingReminders';
  static const String methodGetNotificationPermissionStatus =
      'getNotificationPermissionStatus';
  static const String methodRequestNotificationPermission =
      'requestNotificationPermission';
  static const String methodOpenNotificationSettings =
      'openNotificationSettings';
  static const String methodConsumePendingDestination =
      'consumePendingDestination';
  static const String methodOnOpenDestination = 'onOpenDestination';

  static const String argOwnerUserId = 'ownerUserId';
  static const String argMasterEnabled = 'masterEnabled';
  static const String argWeekdays = 'weekdays';
  static const String argEffectiveFromDateKey = 'effectiveFromDateKey';
  static const String argScheduleHistory = 'scheduleHistory';

  static const String errorInvalidArguments = 'invalid_arguments';
  static const String errorInvalidOwner = 'invalid_owner';
  static const String errorOwnerMismatch = 'owner_mismatch';
  static const String errorInvalidSettings = 'invalid_settings';
  static const String errorInvalidSnapshot = 'invalid_snapshot';
  static const String errorSchedulingFailed = 'scheduling_failed';
  static const String errorStorageError = 'storage_error';

  final MethodChannel _methodChannel;
  final bool? _isAndroidOverride;
  void Function(WorkoutNotificationDestination destination)?
  _destinationHandler;

  bool get _isAndroid =>
      _isAndroidOverride ??
      (!kIsWeb && defaultTargetPlatform == TargetPlatform.android);

  @override
  bool get isSupported => _isAndroid;

  @override
  void setDestinationHandler(
    void Function(WorkoutNotificationDestination destination)? handler,
  ) {
    _destinationHandler = handler;
    if (!_isAndroid) return;
    if (handler == null) {
      _methodChannel.setMethodCallHandler(null);
      return;
    }
    _methodChannel.setMethodCallHandler((call) async {
      if (call.method != methodOnOpenDestination) return;
      final parsed = WorkoutNotificationDestination.fromChannelValue(
        call.arguments,
      );
      if (parsed != null && parsed.isWorkouts) {
        _destinationHandler?.call(parsed);
      }
    });
  }

  @override
  Future<WorkoutNotificationDestination?> consumePendingDestination() async {
    if (!_isAndroid) return null;
    try {
      final raw = await _methodChannel.invokeMethod<Object?>(
        methodConsumePendingDestination,
      );
      final parsed = WorkoutNotificationDestination.fromChannelValue(raw);
      return (parsed != null && parsed.isWorkouts) ? parsed : null;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  @override
  Future<WorkoutReminderResult<WorkoutReminderState>> activateOwner(
    String ownerUserId,
  ) async {
    if (!_isAndroid) {
      return const WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.unsupportedPlatform,
      );
    }
    final normalizedOwner = normalizeWorkoutReminderOwner(ownerUserId);
    if (normalizedOwner == null) {
      return const WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.invalidOwner,
      );
    }
    return _invokeStateMethod(
      methodActivateOwner,
      arguments: <String, Object?>{argOwnerUserId: normalizedOwner},
    );
  }

  @override
  Future<WorkoutReminderResult<WorkoutReminderState>> signOut() async {
    if (!_isAndroid) {
      return const WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.unsupportedPlatform,
      );
    }
    return _invokeStateMethod(methodSignOut);
  }

  @override
  Future<WorkoutReminderResult<WorkoutReminderState>> getSettings({
    String? ownerUserId,
  }) async {
    if (!_isAndroid) {
      return const WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.unsupportedPlatform,
      );
    }
    if (ownerUserId != null) {
      final normalizedOwner = normalizeWorkoutReminderOwner(ownerUserId);
      if (normalizedOwner == null) {
        return const WorkoutReminderFailure<WorkoutReminderState>(
          WorkoutReminderFailureKind.invalidOwner,
        );
      }
      return _invokeStateMethod(
        methodGetSettings,
        arguments: <String, Object?>{argOwnerUserId: normalizedOwner},
      );
    }
    return _invokeStateMethod(methodGetSettings);
  }

  @override
  Future<WorkoutReminderResult<WorkoutReminderState>> saveSettings({
    required String ownerUserId,
    required WorkoutReminderSettings settings,
    bool includeScheduleHistory = false,
  }) async {
    if (!_isAndroid) {
      return const WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.unsupportedPlatform,
      );
    }
    final normalizedOwner = normalizeWorkoutReminderOwner(ownerUserId);
    if (normalizedOwner == null) {
      return const WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.invalidOwner,
      );
    }
    final errors = settings.validate();
    if (errors.isNotEmpty) {
      return WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.invalidSettings,
        validationErrors: errors,
        message: WorkoutReminderSettings.messageForValidationError(
          errors.first,
        ),
      );
    }
    return _invokeStateMethod(
      methodSaveSettings,
      arguments: settings.toSaveChannelMap(
        normalizedOwner,
        includeScheduleHistory: includeScheduleHistory,
      ),
    );
  }

  @override
  Future<WorkoutReminderResult<WorkoutReminderState>> setMasterEnabled({
    required String ownerUserId,
    required bool masterEnabled,
  }) async {
    if (!_isAndroid) {
      return const WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.unsupportedPlatform,
      );
    }
    final normalizedOwner = normalizeWorkoutReminderOwner(ownerUserId);
    if (normalizedOwner == null) {
      return const WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.invalidOwner,
      );
    }
    return _invokeStateMethod(
      methodSetMasterEnabled,
      arguments: <String, Object?>{
        argOwnerUserId: normalizedOwner,
        argMasterEnabled: masterEnabled,
      },
    );
  }

  @override
  Future<WorkoutReminderResult<WorkoutReminderState>> syncWeekdaySchedule({
    required String ownerUserId,
    Set<int>? weekdays,
    String? effectiveFromDateKey,
    List<WorkoutWeekdayScheduleEntry>? scheduleHistory,
  }) async {
    if (!_isAndroid) {
      return const WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.unsupportedPlatform,
      );
    }
    final normalizedOwner = normalizeWorkoutReminderOwner(ownerUserId);
    if (normalizedOwner == null) {
      return const WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.invalidOwner,
      );
    }
    if (weekdays == null && scheduleHistory == null) {
      return const WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.invalidArguments,
        message: 'Either weekdays or scheduleHistory must be provided.',
      );
    }
    List<int>? sortedWeekdays;
    if (weekdays != null) {
      if (!weekdays.every(isValidWorkoutIsoWeekday)) {
        return WorkoutReminderFailure<WorkoutReminderState>(
          WorkoutReminderFailureKind.invalidSettings,
          validationErrors: const <WorkoutSettingsValidationError>[
            WorkoutSettingsValidationError.invalidWeekday,
          ],
          message: WorkoutReminderSettings.messageForValidationError(
            WorkoutSettingsValidationError.invalidWeekday,
          ),
        );
      }
      sortedWeekdays = weekdays.toList()..sort();
    }

    String? normalizedEffectiveDate;
    if (effectiveFromDateKey != null) {
      normalizedEffectiveDate = normalizeWorkoutReminderIsoDate(
        effectiveFromDateKey,
      );
      if (normalizedEffectiveDate == null) {
        return WorkoutReminderFailure<WorkoutReminderState>(
          WorkoutReminderFailureKind.invalidSettings,
          validationErrors: const <WorkoutSettingsValidationError>[
            WorkoutSettingsValidationError.invalidScheduleHistory,
          ],
          message: WorkoutReminderSettings.messageForValidationError(
            WorkoutSettingsValidationError.invalidScheduleHistory,
          ),
        );
      }
    }

    List<WorkoutWeekdayScheduleEntry>? normalizedHistory;
    if (scheduleHistory != null) {
      normalizedHistory = WorkoutEffectiveScheduleResolver.normalizeHistory(
        scheduleHistory,
      );
      if (normalizedHistory == null) {
        return WorkoutReminderFailure<WorkoutReminderState>(
          WorkoutReminderFailureKind.invalidSettings,
          validationErrors: const <WorkoutSettingsValidationError>[
            WorkoutSettingsValidationError.invalidScheduleHistory,
          ],
          message: WorkoutReminderSettings.messageForValidationError(
            WorkoutSettingsValidationError.invalidScheduleHistory,
          ),
        );
      }
    }

    return _invokeStateMethod(
      methodSyncWeekdaySchedule,
      arguments: <String, Object?>{
        argOwnerUserId: normalizedOwner,
        if (sortedWeekdays != null) argWeekdays: sortedWeekdays,
        if (normalizedEffectiveDate != null)
          argEffectiveFromDateKey: normalizedEffectiveDate,
        if (normalizedHistory != null)
          argScheduleHistory: normalizedHistory
              .map((entry) => entry.toChannelMap())
              .toList(growable: false),
      },
    );
  }

  @override
  Future<WorkoutReminderResult<WorkoutReminderState>> syncCompletionSnapshot({
    required String ownerUserId,
    required WorkoutReminderDailyCompletionSnapshot snapshot,
  }) async {
    if (!_isAndroid) {
      return const WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.unsupportedPlatform,
      );
    }
    final normalizedOwner = normalizeWorkoutReminderOwner(ownerUserId);
    if (normalizedOwner == null) {
      return const WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.invalidOwner,
      );
    }
    if (snapshot.ownerUserId != normalizedOwner) {
      return const WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.ownerMismatch,
      );
    }
    return _invokeStateMethod(
      methodSyncCompletionSnapshot,
      arguments: snapshot.toChannelMap(),
    );
  }

  @override
  Future<WorkoutReminderResult<WorkoutReminderState>>
  cancelPendingReminders() async {
    if (!_isAndroid) {
      return const WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.unsupportedPlatform,
      );
    }
    return _invokeStateMethod(methodCancelPendingReminders);
  }

  @override
  Future<WorkoutReminderResult<WorkoutNotificationPermissionSnapshot>>
  getNotificationPermissionStatus() =>
      _invokePermissionMethod(methodGetNotificationPermissionStatus);

  @override
  Future<WorkoutReminderResult<WorkoutNotificationPermissionSnapshot>>
  requestNotificationPermission() =>
      _invokePermissionMethod(methodRequestNotificationPermission);

  @override
  Future<WorkoutReminderResult<bool>> openNotificationSettings() async {
    if (!_isAndroid) {
      return const WorkoutReminderFailure<bool>(
        WorkoutReminderFailureKind.unsupportedPlatform,
      );
    }
    try {
      final raw = await _methodChannel.invokeMethod<Object?>(
        methodOpenNotificationSettings,
      );
      if (raw is bool) {
        return WorkoutReminderSuccess<bool>(raw);
      }
      return const WorkoutReminderFailure<bool>(
        WorkoutReminderFailureKind.unexpected,
      );
    } on MissingPluginException {
      return const WorkoutReminderFailure<bool>(
        WorkoutReminderFailureKind.unavailable,
      );
    } on PlatformException catch (error) {
      return WorkoutReminderFailure<bool>(
        _mapPlatformErrorCode(error.code),
        errorCode: error.code,
        message: error.message,
      );
    }
  }

  Future<WorkoutReminderResult<WorkoutNotificationPermissionSnapshot>>
  _invokePermissionMethod(String method) async {
    if (!_isAndroid) {
      return const WorkoutReminderFailure<
        WorkoutNotificationPermissionSnapshot
      >(WorkoutReminderFailureKind.unsupportedPlatform);
    }
    try {
      final raw = await _methodChannel.invokeMethod<Object?>(method);
      if (raw is Map<Object?, Object?>) {
        final parsed = WorkoutNotificationPermissionSnapshot.fromChannelMap(raw);
        if (parsed.status == WorkoutReminderPermissionStatus.unavailable) {
          return const WorkoutReminderFailure<
            WorkoutNotificationPermissionSnapshot
          >(WorkoutReminderFailureKind.unexpected);
        }
        return WorkoutReminderSuccess<WorkoutNotificationPermissionSnapshot>(
          parsed,
        );
      }
      return const WorkoutReminderFailure<
        WorkoutNotificationPermissionSnapshot
      >(WorkoutReminderFailureKind.unexpected);
    } on MissingPluginException {
      return const WorkoutReminderFailure<
        WorkoutNotificationPermissionSnapshot
      >(WorkoutReminderFailureKind.unavailable);
    } on PlatformException catch (error) {
      return WorkoutReminderFailure<WorkoutNotificationPermissionSnapshot>(
        _mapPlatformErrorCode(error.code),
        errorCode: error.code,
        message: error.message,
      );
    }
  }

  Future<WorkoutReminderResult<WorkoutReminderState>> _invokeStateMethod(
    String method, {
    Map<String, Object?>? arguments,
  }) async {
    try {
      final raw = await _methodChannel.invokeMethod<Object?>(method, arguments);
      if (raw is Map<Object?, Object?>) {
        final parsed = WorkoutReminderState.fromChannelMap(raw);
        if (parsed == null) {
          return const WorkoutReminderFailure<WorkoutReminderState>(
            WorkoutReminderFailureKind.unexpected,
          );
        }
        if (!parsed.isSchemaSupported) {
          return WorkoutReminderFailure<WorkoutReminderState>(
            WorkoutReminderFailureKind.storageError,
            state: parsed,
            errorCode: errorStorageError,
            message: 'Unsupported workout reminder store schema.',
          );
        }
        return WorkoutReminderSuccess<WorkoutReminderState>(parsed);
      }
      return const WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.unexpected,
      );
    } on MissingPluginException {
      return const WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.unavailable,
      );
    } on PlatformException catch (error) {
      final kind = _mapPlatformErrorCode(error.code);
      WorkoutReminderState? attachedState;
      var validationErrors = const <WorkoutSettingsValidationError>[];
      String? storeStatus;
      final details = error.details;
      if (details is Map<Object?, Object?>) {
        final rawErrors = details['validationErrors'];
        if (rawErrors is List<Object?>) {
          validationErrors = rawErrors
              .map(WorkoutSettingsValidationError.fromId)
              .whereType<WorkoutSettingsValidationError>()
              .toList(growable: false);
        }
        final rawStoreStatus = details['storeStatus'];
        if (rawStoreStatus is String && rawStoreStatus.trim().isNotEmpty) {
          storeStatus = rawStoreStatus.trim();
        }
        if (kind == WorkoutReminderFailureKind.schedulingFailed) {
          attachedState = WorkoutReminderState.fromChannelMap(
            details,
            allowErrorPayload: true,
          );
        }
      }
      return WorkoutReminderFailure<WorkoutReminderState>(
        kind,
        state: attachedState,
        validationErrors: validationErrors,
        storeStatus: storeStatus,
        errorCode: error.code,
        message: error.message,
      );
    }
  }

  static WorkoutReminderFailureKind _mapPlatformErrorCode(String code) =>
      switch (code) {
        errorInvalidOwner => WorkoutReminderFailureKind.invalidOwner,
        errorOwnerMismatch => WorkoutReminderFailureKind.ownerMismatch,
        errorInvalidSettings => WorkoutReminderFailureKind.invalidSettings,
        errorInvalidSnapshot => WorkoutReminderFailureKind.invalidSnapshot,
        errorInvalidArguments => WorkoutReminderFailureKind.invalidArguments,
        errorSchedulingFailed => WorkoutReminderFailureKind.schedulingFailed,
        errorStorageError => WorkoutReminderFailureKind.storageError,
        _ => WorkoutReminderFailureKind.unexpected,
      };
}

/// Safe fallback repository used when native workout reminder support is
/// disabled or running outside Android.
class UnavailableWorkoutReminderRepository
    implements WorkoutReminderRepository {
  const UnavailableWorkoutReminderRepository();

  @override
  bool get isSupported => false;

  @override
  Future<WorkoutReminderResult<WorkoutReminderState>> activateOwner(
    String ownerUserId,
  ) async => const WorkoutReminderFailure<WorkoutReminderState>(
    WorkoutReminderFailureKind.unsupportedPlatform,
  );

  @override
  Future<WorkoutReminderResult<WorkoutReminderState>>
  cancelPendingReminders() async =>
      const WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.unsupportedPlatform,
      );

  @override
  Future<WorkoutNotificationDestination?> consumePendingDestination() async =>
      null;

  @override
  Future<WorkoutReminderResult<WorkoutNotificationPermissionSnapshot>>
  getNotificationPermissionStatus() async =>
      const WorkoutReminderFailure<WorkoutNotificationPermissionSnapshot>(
        WorkoutReminderFailureKind.unsupportedPlatform,
      );

  @override
  Future<WorkoutReminderResult<WorkoutReminderState>> getSettings({
    String? ownerUserId,
  }) async => const WorkoutReminderFailure<WorkoutReminderState>(
    WorkoutReminderFailureKind.unsupportedPlatform,
  );

  @override
  Future<WorkoutReminderResult<bool>> openNotificationSettings() async =>
      const WorkoutReminderFailure<bool>(
        WorkoutReminderFailureKind.unsupportedPlatform,
      );

  @override
  Future<WorkoutReminderResult<WorkoutNotificationPermissionSnapshot>>
  requestNotificationPermission() async =>
      const WorkoutReminderFailure<WorkoutNotificationPermissionSnapshot>(
        WorkoutReminderFailureKind.unsupportedPlatform,
      );

  @override
  Future<WorkoutReminderResult<WorkoutReminderState>> saveSettings({
    required String ownerUserId,
    required WorkoutReminderSettings settings,
    bool includeScheduleHistory = false,
  }) async => const WorkoutReminderFailure<WorkoutReminderState>(
    WorkoutReminderFailureKind.unsupportedPlatform,
  );

  @override
  Future<WorkoutReminderResult<WorkoutReminderState>> setMasterEnabled({
    required String ownerUserId,
    required bool masterEnabled,
  }) async => const WorkoutReminderFailure<WorkoutReminderState>(
    WorkoutReminderFailureKind.unsupportedPlatform,
  );

  @override
  void setDestinationHandler(
    void Function(WorkoutNotificationDestination destination)? handler,
  ) {}

  @override
  Future<WorkoutReminderResult<WorkoutReminderState>> signOut() async =>
      const WorkoutReminderFailure<WorkoutReminderState>(
        WorkoutReminderFailureKind.unsupportedPlatform,
      );

  @override
  Future<WorkoutReminderResult<WorkoutReminderState>> syncCompletionSnapshot({
    required String ownerUserId,
    required WorkoutReminderDailyCompletionSnapshot snapshot,
  }) async => const WorkoutReminderFailure<WorkoutReminderState>(
    WorkoutReminderFailureKind.unsupportedPlatform,
  );

  @override
  Future<WorkoutReminderResult<WorkoutReminderState>> syncWeekdaySchedule({
    required String ownerUserId,
    Set<int>? weekdays,
    String? effectiveFromDateKey,
    List<WorkoutWeekdayScheduleEntry>? scheduleHistory,
  }) async => const WorkoutReminderFailure<WorkoutReminderState>(
    WorkoutReminderFailureKind.unsupportedPlatform,
  );
}
