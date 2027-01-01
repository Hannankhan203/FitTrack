import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../domain/meal_entry.dart';
import '../domain/nutrition_reminder_repository.dart';
import '../domain/nutrition_reminder_settings.dart';

/// MethodChannel implementation of [NutritionReminderRepository] backed by
/// native Android `NutritionReminderChannelHandler`.
///
/// Uses the dedicated channel [methodChannelName]
/// (`com.example.fittrack/nutrition_reminder`) without touching Hydration or
/// Step Tracking channels. Never auto-prompts notification permissions.
class MethodChannelNutritionReminderService
    implements NutritionReminderRepository {
  MethodChannelNutritionReminderService({
    MethodChannel? methodChannel,
    this._isAndroidOverride,
  }) : _methodChannel = methodChannel ?? const MethodChannel(methodChannelName);

  static const String methodChannelName =
      'com.example.fittrack/nutrition_reminder';

  static const String methodActivateOwner = 'activateOwner';
  static const String methodGetSettings = 'getSettings';
  static const String methodSaveSettings = 'saveSettings';
  static const String methodSetMasterEnabled = 'setMasterEnabled';
  static const String methodUpdateMealConfig = 'updateMealConfig';
  static const String methodSignOut = 'signOut';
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
  static const String argMealType = 'mealType';
  static const String argEnabled = 'enabled';
  static const String argMinuteOfDay = 'minuteOfDay';

  static const String errorInvalidArguments = 'invalid_arguments';
  static const String errorInvalidOwner = 'invalid_owner';
  static const String errorOwnerMismatch = 'owner_mismatch';
  static const String errorInvalidMealType = 'invalid_meal_type';
  static const String errorInvalidSettings = 'invalid_settings';
  static const String errorSchedulingFailed = 'scheduling_failed';
  static const String errorStorageError = 'storage_error';

  final MethodChannel _methodChannel;
  final bool? _isAndroidOverride;
  void Function(NutritionNotificationDestination destination)?
  _destinationHandler;

  bool get _isAndroid =>
      _isAndroidOverride ??
      (!kIsWeb && defaultTargetPlatform == TargetPlatform.android);

  @override
  bool get isSupported => _isAndroid;

  @override
  void setDestinationHandler(
    void Function(NutritionNotificationDestination destination)? handler,
  ) {
    _destinationHandler = handler;
    if (!_isAndroid) return;
    if (handler == null) {
      _methodChannel.setMethodCallHandler(null);
      return;
    }
    _methodChannel.setMethodCallHandler((call) async {
      if (call.method != methodOnOpenDestination) return;
      final parsed = NutritionNotificationDestination.fromChannelValue(
        call.arguments,
      );
      if (parsed != null && parsed.isNutrition) {
        _destinationHandler?.call(parsed);
      }
    });
  }

  @override
  Future<NutritionNotificationDestination?> consumePendingDestination() async {
    if (!_isAndroid) return null;
    try {
      final raw = await _methodChannel.invokeMethod<Object?>(
        methodConsumePendingDestination,
      );
      final parsed = NutritionNotificationDestination.fromChannelValue(raw);
      return (parsed != null && parsed.isNutrition) ? parsed : null;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  @override
  Future<NutritionReminderResult<NutritionReminderState>> activateOwner(
    String ownerUserId,
  ) async {
    if (!_isAndroid) {
      return const NutritionReminderFailure<NutritionReminderState>(
        NutritionReminderFailureKind.unsupportedPlatform,
      );
    }
    final normalizedOwner = normalizeNutritionReminderOwner(ownerUserId);
    if (normalizedOwner == null) {
      return const NutritionReminderFailure<NutritionReminderState>(
        NutritionReminderFailureKind.invalidOwner,
      );
    }
    return _invokeStateMethod(
      methodActivateOwner,
      arguments: <String, Object?>{argOwnerUserId: normalizedOwner},
    );
  }

  @override
  Future<NutritionReminderResult<NutritionReminderState>> getSettings({
    String? ownerUserId,
  }) async {
    if (!_isAndroid) {
      return const NutritionReminderFailure<NutritionReminderState>(
        NutritionReminderFailureKind.unsupportedPlatform,
      );
    }
    final Map<String, Object?>? arguments;
    if (ownerUserId != null) {
      final normalizedOwner = normalizeNutritionReminderOwner(ownerUserId);
      if (normalizedOwner == null) {
        return const NutritionReminderFailure<NutritionReminderState>(
          NutritionReminderFailureKind.invalidOwner,
        );
      }
      arguments = <String, Object?>{argOwnerUserId: normalizedOwner};
    } else {
      arguments = null;
    }
    return _invokeStateMethod(methodGetSettings, arguments: arguments);
  }

  @override
  Future<NutritionReminderResult<NutritionReminderState>> saveSettings({
    required String ownerUserId,
    required NutritionReminderSettings settings,
  }) async {
    if (!_isAndroid) {
      return const NutritionReminderFailure<NutritionReminderState>(
        NutritionReminderFailureKind.unsupportedPlatform,
      );
    }
    final normalizedOwner = normalizeNutritionReminderOwner(ownerUserId);
    if (normalizedOwner == null) {
      return const NutritionReminderFailure<NutritionReminderState>(
        NutritionReminderFailureKind.invalidOwner,
      );
    }
    return _invokeStateMethod(
      methodSaveSettings,
      arguments: settings.toSaveChannelMap(normalizedOwner),
    );
  }

  @override
  Future<NutritionReminderResult<NutritionReminderState>> setMasterEnabled({
    required String ownerUserId,
    required bool masterEnabled,
  }) async {
    if (!_isAndroid) {
      return const NutritionReminderFailure<NutritionReminderState>(
        NutritionReminderFailureKind.unsupportedPlatform,
      );
    }
    final normalizedOwner = normalizeNutritionReminderOwner(ownerUserId);
    if (normalizedOwner == null) {
      return const NutritionReminderFailure<NutritionReminderState>(
        NutritionReminderFailureKind.invalidOwner,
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
  Future<NutritionReminderResult<NutritionReminderState>> updateMealConfig({
    required String ownerUserId,
    required MealType mealType,
    required bool enabled,
    required int minuteOfDay,
  }) async {
    if (!_isAndroid) {
      return const NutritionReminderFailure<NutritionReminderState>(
        NutritionReminderFailureKind.unsupportedPlatform,
      );
    }
    final normalizedOwner = normalizeNutritionReminderOwner(ownerUserId);
    if (normalizedOwner == null) {
      return const NutritionReminderFailure<NutritionReminderState>(
        NutritionReminderFailureKind.invalidOwner,
      );
    }
    final validationError = NutritionMealReminderConfig.validate(
      mealType: mealType,
      minuteOfDay: minuteOfDay,
    );
    if (validationError != null) {
      return NutritionReminderFailure<NutritionReminderState>(
        NutritionReminderFailureKind.invalidSettings,
        validationError: validationError,
        mealType: mealType,
        message: NutritionMealReminderConfig.messageForError(
          validationError,
          mealType: mealType,
        ),
      );
    }
    return _invokeStateMethod(
      methodUpdateMealConfig,
      arguments: <String, Object?>{
        argOwnerUserId: normalizedOwner,
        argMealType: mealType.id,
        argEnabled: enabled,
        argMinuteOfDay: minuteOfDay,
      },
    );
  }

  @override
  Future<NutritionReminderResult<NutritionReminderState>> signOut() {
    if (!_isAndroid) {
      return Future<NutritionReminderResult<NutritionReminderState>>.value(
        const NutritionReminderFailure<NutritionReminderState>(
          NutritionReminderFailureKind.unsupportedPlatform,
        ),
      );
    }
    return _invokeStateMethod(methodSignOut);
  }

  @override
  Future<NutritionReminderResult<NutritionNotificationPermissionSnapshot>>
  getNotificationPermissionStatus() =>
      _invokePermissionMethod(methodGetNotificationPermissionStatus);

  @override
  Future<NutritionReminderResult<NutritionNotificationPermissionSnapshot>>
  requestNotificationPermission() =>
      _invokePermissionMethod(methodRequestNotificationPermission);

  @override
  Future<NutritionReminderResult<bool>> openNotificationSettings() async {
    if (!_isAndroid) {
      return const NutritionReminderFailure<bool>(
        NutritionReminderFailureKind.unsupportedPlatform,
      );
    }
    try {
      final raw = await _methodChannel.invokeMethod<Object?>(
        methodOpenNotificationSettings,
      );
      if (raw is bool) {
        return NutritionReminderSuccess<bool>(raw);
      }
      return const NutritionReminderFailure<bool>(
        NutritionReminderFailureKind.unexpected,
      );
    } on MissingPluginException {
      return const NutritionReminderFailure<bool>(
        NutritionReminderFailureKind.unavailable,
      );
    } on PlatformException catch (error) {
      return NutritionReminderFailure<bool>(
        _mapPlatformErrorCode(error.code),
        errorCode: error.code,
        message: error.message,
      );
    }
  }

  Future<NutritionReminderResult<NutritionNotificationPermissionSnapshot>>
  _invokePermissionMethod(String method) async {
    if (!_isAndroid) {
      return const NutritionReminderFailure<
        NutritionNotificationPermissionSnapshot
      >(NutritionReminderFailureKind.unsupportedPlatform);
    }
    try {
      final raw = await _methodChannel.invokeMethod<Object?>(method);
      if (raw is Map<Object?, Object?>) {
        final parsed = NutritionNotificationPermissionSnapshot.fromChannelMap(
          raw,
        );
        if (parsed.status ==
            NutritionNotificationPermissionStatus.unavailable) {
          return const NutritionReminderFailure<
            NutritionNotificationPermissionSnapshot
          >(NutritionReminderFailureKind.unexpected);
        }
        return NutritionReminderSuccess<
          NutritionNotificationPermissionSnapshot
        >(parsed);
      }
      return const NutritionReminderFailure<
        NutritionNotificationPermissionSnapshot
      >(NutritionReminderFailureKind.unexpected);
    } on MissingPluginException {
      return const NutritionReminderFailure<
        NutritionNotificationPermissionSnapshot
      >(NutritionReminderFailureKind.unavailable);
    } on PlatformException catch (error) {
      return NutritionReminderFailure<NutritionNotificationPermissionSnapshot>(
        _mapPlatformErrorCode(error.code),
        errorCode: error.code,
        message: error.message,
      );
    }
  }

  Future<NutritionReminderResult<NutritionReminderState>> _invokeStateMethod(
    String method, {
    Map<String, Object?>? arguments,
  }) async {
    try {
      final raw = await _methodChannel.invokeMethod<Object?>(method, arguments);
      if (raw is Map<Object?, Object?>) {
        final parsed = NutritionReminderState.fromChannelMap(raw);
        if (parsed == null) {
          return const NutritionReminderFailure<NutritionReminderState>(
            NutritionReminderFailureKind.unexpected,
          );
        }
        if (!parsed.isSchemaSupported) {
          return NutritionReminderFailure<NutritionReminderState>(
            NutritionReminderFailureKind.storageError,
            state: parsed,
            errorCode: errorStorageError,
            message: 'Unsupported nutrition reminder store schema.',
          );
        }
        return NutritionReminderSuccess<NutritionReminderState>(parsed);
      }
      return const NutritionReminderFailure<NutritionReminderState>(
        NutritionReminderFailureKind.unexpected,
      );
    } on MissingPluginException {
      return const NutritionReminderFailure<NutritionReminderState>(
        NutritionReminderFailureKind.unavailable,
      );
    } on PlatformException catch (error) {
      final kind = _mapPlatformErrorCode(error.code);
      NutritionReminderState? attachedState;
      NutritionReminderValidationError? validationError;
      MealType? mealType;
      String? storeStatus;
      final details = error.details;
      if (details is Map<Object?, Object?>) {
        validationError = NutritionReminderValidationError.fromId(
          details['validationError'],
        );
        mealType = tryParseNutritionMealType(details['mealType']);
        final rawStoreStatus = details['storeStatus'];
        if (rawStoreStatus is String && rawStoreStatus.trim().isNotEmpty) {
          storeStatus = rawStoreStatus.trim();
        }
        if (kind == NutritionReminderFailureKind.schedulingFailed) {
          attachedState = NutritionReminderState.fromChannelMap(
            details,
            allowErrorPayload: true,
          );
        }
      }
      return NutritionReminderFailure<NutritionReminderState>(
        kind,
        state: attachedState,
        validationError: validationError,
        mealType: mealType,
        storeStatus: storeStatus,
        errorCode: error.code,
        message: error.message,
      );
    }
  }

  static NutritionReminderFailureKind _mapPlatformErrorCode(String code) =>
      switch (code) {
        errorInvalidOwner => NutritionReminderFailureKind.invalidOwner,
        errorOwnerMismatch => NutritionReminderFailureKind.ownerMismatch,
        errorInvalidMealType => NutritionReminderFailureKind.invalidMealType,
        errorInvalidSettings => NutritionReminderFailureKind.invalidSettings,
        errorInvalidArguments => NutritionReminderFailureKind.invalidArguments,
        errorSchedulingFailed => NutritionReminderFailureKind.schedulingFailed,
        errorStorageError => NutritionReminderFailureKind.storageError,
        _ => NutritionReminderFailureKind.unexpected,
      };
}

/// Safe fallback implementation when native nutrition reminders are unavailable.
class UnavailableNutritionReminderRepository
    implements NutritionReminderRepository {
  const UnavailableNutritionReminderRepository();

  @override
  bool get isSupported => false;

  @override
  Future<NutritionReminderResult<NutritionReminderState>> activateOwner(
    String ownerUserId,
  ) async => const NutritionReminderFailure<NutritionReminderState>(
    NutritionReminderFailureKind.unsupportedPlatform,
  );

  @override
  Future<NutritionReminderResult<NutritionReminderState>> getSettings({
    String? ownerUserId,
  }) async => const NutritionReminderFailure<NutritionReminderState>(
    NutritionReminderFailureKind.unsupportedPlatform,
  );

  @override
  Future<NutritionReminderResult<NutritionReminderState>> saveSettings({
    required String ownerUserId,
    required NutritionReminderSettings settings,
  }) async => const NutritionReminderFailure<NutritionReminderState>(
    NutritionReminderFailureKind.unsupportedPlatform,
  );

  @override
  Future<NutritionReminderResult<NutritionReminderState>> setMasterEnabled({
    required String ownerUserId,
    required bool masterEnabled,
  }) async => const NutritionReminderFailure<NutritionReminderState>(
    NutritionReminderFailureKind.unsupportedPlatform,
  );

  @override
  Future<NutritionReminderResult<NutritionReminderState>> updateMealConfig({
    required String ownerUserId,
    required MealType mealType,
    required bool enabled,
    required int minuteOfDay,
  }) async => const NutritionReminderFailure<NutritionReminderState>(
    NutritionReminderFailureKind.unsupportedPlatform,
  );

  @override
  Future<NutritionReminderResult<NutritionReminderState>> signOut() async =>
      const NutritionReminderFailure<NutritionReminderState>(
        NutritionReminderFailureKind.unsupportedPlatform,
      );

  @override
  Future<NutritionReminderResult<NutritionNotificationPermissionSnapshot>>
  getNotificationPermissionStatus() async =>
      const NutritionReminderFailure<NutritionNotificationPermissionSnapshot>(
        NutritionReminderFailureKind.unsupportedPlatform,
      );

  @override
  Future<NutritionReminderResult<NutritionNotificationPermissionSnapshot>>
  requestNotificationPermission() async =>
      const NutritionReminderFailure<NutritionNotificationPermissionSnapshot>(
        NutritionReminderFailureKind.unsupportedPlatform,
      );

  @override
  Future<NutritionReminderResult<bool>> openNotificationSettings() async =>
      const NutritionReminderFailure<bool>(
        NutritionReminderFailureKind.unsupportedPlatform,
      );

  @override
  Future<NutritionNotificationDestination?> consumePendingDestination() async =>
      null;

  @override
  void setDestinationHandler(
    void Function(NutritionNotificationDestination destination)? handler,
  ) {}
}
