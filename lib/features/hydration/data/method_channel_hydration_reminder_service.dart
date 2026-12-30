import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../domain/hydration_reminder_repository.dart';
import '../domain/hydration_reminder_settings.dart';

/// MethodChannel implementation of [HydrationReminderRepository] backed by
/// FitTrack's native Android `HydrationReminderChannelHandler`.
///
/// Uses the dedicated [methodChannelName] (`com.example.fittrack/hydration_reminder`)
/// without touching FitTrack's step-tracking notification or sensor channels.
/// Never auto-triggers OS runtime notification permission requests at startup.
class MethodChannelHydrationReminderService
    implements HydrationReminderRepository {
  MethodChannelHydrationReminderService({
    MethodChannel? methodChannel,
    this._isAndroidOverride,
  }) : _methodChannel =
           methodChannel ?? const MethodChannel(methodChannelName);

  static const String methodChannelName =
      'com.example.fittrack/hydration_reminder';

  static const String methodCheckPermission = 'checkPermission';
  static const String methodRequestPermission = 'requestPermission';
  static const String methodOpenNotificationSettings =
      'openNotificationSettings';
  static const String methodActivateOwner = 'activateOwner';
  static const String methodGetSchedulingState = 'getSchedulingState';
  static const String methodSaveAndActivateSettings =
      'saveAndActivateSettings';
  static const String methodDisableAndCancel = 'disableAndCancel';
  static const String methodSyncHydrationSnapshot = 'syncHydrationSnapshot';
  static const String methodClearActiveOwner = 'clearActiveOwner';
  static const String methodConsumePendingDestination =
      'consumePendingDestination';
  static const String methodOnOpenDestination = 'onOpenDestination';
  static const String destinationHydration = 'hydration';

  static const String errorInvalidArguments = 'invalid_arguments';
  static const String errorInvalidOwner = 'invalid_owner';
  static const String errorOwnerMismatch = 'owner_mismatch';
  static const String errorInvalidSettings = 'invalid_settings';
  static const String errorSchedulingFailed = 'scheduling_failed';
  static const String errorStorageError = 'storage_error';

  final MethodChannel _methodChannel;
  final bool? _isAndroidOverride;
  void Function(String destination)? _destinationHandler;

  bool get _isAndroid =>
      _isAndroidOverride ??
      (!kIsWeb && defaultTargetPlatform == TargetPlatform.android);

  @override
  bool get isSupported => _isAndroid;

  @override
  void setDestinationHandler(void Function(String destination)? handler) {
    _destinationHandler = handler;
    if (!_isAndroid) return;
    if (handler == null) {
      _methodChannel.setMethodCallHandler(null);
      return;
    }
    _methodChannel.setMethodCallHandler((call) async {
      if (call.method == methodOnOpenDestination && call.arguments is String) {
        final destination = (call.arguments as String).trim();
        if (destination.isNotEmpty) {
          _destinationHandler?.call(destination);
        }
      }
    });
  }

  @override
  Future<String?> consumePendingDestination() async {
    if (!_isAndroid) return null;
    try {
      final raw = await _methodChannel.invokeMethod<Object?>(
        methodConsumePendingDestination,
      );
      if (raw is String) {
        final clean = raw.trim();
        return clean == destinationHydration ? clean : null;
      }
      return null;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  @override
  Future<HydrationReminderResult<HydrationNotificationPermissionSnapshot>>
  checkPermission() => _invokePermissionMethod(methodCheckPermission);

  @override
  Future<HydrationReminderResult<HydrationNotificationPermissionSnapshot>>
  requestPermission() => _invokePermissionMethod(methodRequestPermission);

  @override
  Future<HydrationReminderResult<bool>> openNotificationSettings() async {
    if (!_isAndroid) {
      return const HydrationReminderFailure<bool>(
        HydrationReminderFailureKind.unsupportedPlatform,
      );
    }
    try {
      final raw = await _methodChannel.invokeMethod<Object?>(
        methodOpenNotificationSettings,
      );
      if (raw is bool) {
        return HydrationReminderSuccess<bool>(raw);
      }
      return const HydrationReminderFailure<bool>(
        HydrationReminderFailureKind.unexpected,
      );
    } on MissingPluginException {
      return const HydrationReminderFailure<bool>(
        HydrationReminderFailureKind.unavailable,
      );
    } on PlatformException catch (error) {
      return HydrationReminderFailure<bool>(
        _mapPlatformErrorCode(error.code),
        errorCode: error.code,
      );
    }
  }

  @override
  Future<HydrationReminderResult<HydrationReminderSchedulingState>>
  activateOwner(String ownerUserId) async {
    if (!_isAndroid) {
      return const HydrationReminderFailure<HydrationReminderSchedulingState>(
        HydrationReminderFailureKind.unsupportedPlatform,
      );
    }
    final normalizedOwner = normalizeHydrationReminderOwner(ownerUserId);
    if (normalizedOwner == null) {
      return const HydrationReminderFailure<HydrationReminderSchedulingState>(
        HydrationReminderFailureKind.invalidOwner,
      );
    }
    return _invokeStateMethod(
      methodActivateOwner,
      arguments: <String, Object?>{'ownerUserId': normalizedOwner},
    );
  }

  @override
  Future<HydrationReminderResult<HydrationReminderSchedulingState>>
  getSchedulingState() {
    if (!_isAndroid) {
      return Future<
        HydrationReminderResult<HydrationReminderSchedulingState>
      >.value(
        const HydrationReminderFailure<HydrationReminderSchedulingState>(
          HydrationReminderFailureKind.unsupportedPlatform,
        ),
      );
    }
    return _invokeStateMethod(methodGetSchedulingState);
  }

  @override
  Future<HydrationReminderResult<HydrationReminderSchedulingState>>
  saveAndActivateSettings({
    required String ownerUserId,
    required HydrationReminderSettings settings,
    HydrationDailySnapshot? snapshot,
  }) async {
    if (!_isAndroid) {
      return const HydrationReminderFailure<HydrationReminderSchedulingState>(
        HydrationReminderFailureKind.unsupportedPlatform,
      );
    }
    final normalizedOwner = normalizeHydrationReminderOwner(ownerUserId);
    if (normalizedOwner == null) {
      return const HydrationReminderFailure<HydrationReminderSchedulingState>(
        HydrationReminderFailureKind.invalidOwner,
      );
    }
    return _invokeStateMethod(
      methodSaveAndActivateSettings,
      arguments: settings.toSaveChannelMap(normalizedOwner, snapshot: snapshot),
    );
  }

  @override
  Future<HydrationReminderResult<HydrationReminderSchedulingState>>
  disableAndCancel({String? ownerUserId}) async {
    if (!_isAndroid) {
      return const HydrationReminderFailure<HydrationReminderSchedulingState>(
        HydrationReminderFailureKind.unsupportedPlatform,
      );
    }
    final Map<String, Object?>? arguments;
    if (ownerUserId != null) {
      final normalizedOwner = normalizeHydrationReminderOwner(ownerUserId);
      if (normalizedOwner == null) {
        return const HydrationReminderFailure<HydrationReminderSchedulingState>(
          HydrationReminderFailureKind.invalidOwner,
        );
      }
      arguments = <String, Object?>{'ownerUserId': normalizedOwner};
    } else {
      arguments = null;
    }
    return _invokeStateMethod(methodDisableAndCancel, arguments: arguments);
  }

  @override
  Future<HydrationReminderResult<HydrationReminderSchedulingState>>
  syncHydrationSnapshot({
    required String ownerUserId,
    required HydrationDailySnapshot snapshot,
  }) async {
    if (!_isAndroid) {
      return const HydrationReminderFailure<HydrationReminderSchedulingState>(
        HydrationReminderFailureKind.unsupportedPlatform,
      );
    }
    final normalizedOwner = normalizeHydrationReminderOwner(ownerUserId);
    if (normalizedOwner == null) {
      return const HydrationReminderFailure<HydrationReminderSchedulingState>(
        HydrationReminderFailureKind.invalidOwner,
      );
    }
    return _invokeStateMethod(
      methodSyncHydrationSnapshot,
      arguments: snapshot.toChannelMap(normalizedOwner),
    );
  }

  @override
  Future<HydrationReminderResult<HydrationReminderSchedulingState>>
  clearActiveOwner() {
    if (!_isAndroid) {
      return Future<
        HydrationReminderResult<HydrationReminderSchedulingState>
      >.value(
        const HydrationReminderFailure<HydrationReminderSchedulingState>(
          HydrationReminderFailureKind.unsupportedPlatform,
        ),
      );
    }
    return _invokeStateMethod(methodClearActiveOwner);
  }

  Future<HydrationReminderResult<HydrationNotificationPermissionSnapshot>>
  _invokePermissionMethod(String method) async {
    if (!_isAndroid) {
      return const HydrationReminderFailure<
        HydrationNotificationPermissionSnapshot
      >(HydrationReminderFailureKind.unsupportedPlatform);
    }
    try {
      final raw = await _methodChannel.invokeMethod<Object?>(method);
      if (raw is Map<Object?, Object?>) {
        final parsed = HydrationNotificationPermissionSnapshot.fromChannelMap(
          raw,
        );
        if (parsed.status == HydrationNotificationPermissionStatus.unavailable) {
          return const HydrationReminderFailure<
            HydrationNotificationPermissionSnapshot
          >(HydrationReminderFailureKind.unexpected);
        }
        return HydrationReminderSuccess<
          HydrationNotificationPermissionSnapshot
        >(parsed);
      }
      return const HydrationReminderFailure<
        HydrationNotificationPermissionSnapshot
      >(HydrationReminderFailureKind.unexpected);
    } on MissingPluginException {
      return const HydrationReminderFailure<
        HydrationNotificationPermissionSnapshot
      >(HydrationReminderFailureKind.unavailable);
    } on PlatformException catch (error) {
      return HydrationReminderFailure<HydrationNotificationPermissionSnapshot>(
        _mapPlatformErrorCode(error.code),
        errorCode: error.code,
      );
    }
  }

  Future<HydrationReminderResult<HydrationReminderSchedulingState>>
  _invokeStateMethod(String method, {Map<String, Object?>? arguments}) async {
    try {
      final raw = await _methodChannel.invokeMethod<Object?>(
        method,
        arguments,
      );
      if (raw is Map<Object?, Object?>) {
        final parsed = HydrationReminderSchedulingState.fromChannelMap(raw);
        if (parsed == null) {
          return const HydrationReminderFailure<
            HydrationReminderSchedulingState
          >(HydrationReminderFailureKind.unexpected);
        }
        return HydrationReminderSuccess<HydrationReminderSchedulingState>(
          parsed,
        );
      }
      return const HydrationReminderFailure<HydrationReminderSchedulingState>(
        HydrationReminderFailureKind.unexpected,
      );
    } on MissingPluginException {
      return const HydrationReminderFailure<HydrationReminderSchedulingState>(
        HydrationReminderFailureKind.unavailable,
      );
    } on PlatformException catch (error) {
      final kind = _mapPlatformErrorCode(error.code);
      HydrationReminderSchedulingState? attachedState;
      HydrationReminderValidationError? validationError;
      final details = error.details;
      if (details is Map<Object?, Object?>) {
        if (kind == HydrationReminderFailureKind.schedulingFailed) {
          attachedState = HydrationReminderSchedulingState.fromChannelMap(
            details,
          );
        } else if (kind == HydrationReminderFailureKind.invalidSettings) {
          validationError = HydrationReminderValidationError.fromId(
            details['validationError'],
          );
        }
      }
      return HydrationReminderFailure<HydrationReminderSchedulingState>(
        kind,
        schedulingState: attachedState,
        validationError: validationError,
        errorCode: error.code,
      );
    }
  }

  static HydrationReminderFailureKind _mapPlatformErrorCode(String code) =>
      switch (code) {
        errorInvalidOwner => HydrationReminderFailureKind.invalidOwner,
        errorOwnerMismatch => HydrationReminderFailureKind.ownerMismatch,
        errorInvalidSettings => HydrationReminderFailureKind.invalidSettings,
        errorInvalidArguments => HydrationReminderFailureKind.invalidArguments,
        errorSchedulingFailed => HydrationReminderFailureKind.schedulingFailed,
        errorStorageError => HydrationReminderFailureKind.storageError,
        _ => HydrationReminderFailureKind.unexpected,
      };
}

/// Safe fallback implementation when native hydration reminder support is
/// intentionally disabled or unavailable.
class UnavailableHydrationReminderRepository
    implements HydrationReminderRepository {
  const UnavailableHydrationReminderRepository();

  @override
  bool get isSupported => false;

  @override
  Future<HydrationReminderResult<HydrationReminderSchedulingState>>
  activateOwner(String ownerUserId) async =>
      const HydrationReminderFailure<HydrationReminderSchedulingState>(
        HydrationReminderFailureKind.unsupportedPlatform,
      );

  @override
  Future<HydrationReminderResult<HydrationNotificationPermissionSnapshot>>
  checkPermission() async =>
      const HydrationReminderFailure<HydrationNotificationPermissionSnapshot>(
        HydrationReminderFailureKind.unsupportedPlatform,
      );

  @override
  Future<HydrationReminderResult<HydrationReminderSchedulingState>>
  clearActiveOwner() async =>
      const HydrationReminderFailure<HydrationReminderSchedulingState>(
        HydrationReminderFailureKind.unsupportedPlatform,
      );

  @override
  Future<String?> consumePendingDestination() async => null;

  @override
  Future<HydrationReminderResult<HydrationReminderSchedulingState>>
  disableAndCancel({String? ownerUserId}) async =>
      const HydrationReminderFailure<HydrationReminderSchedulingState>(
        HydrationReminderFailureKind.unsupportedPlatform,
      );

  @override
  Future<HydrationReminderResult<HydrationReminderSchedulingState>>
  getSchedulingState() async =>
      const HydrationReminderFailure<HydrationReminderSchedulingState>(
        HydrationReminderFailureKind.unsupportedPlatform,
      );

  @override
  Future<HydrationReminderResult<bool>> openNotificationSettings() async =>
      const HydrationReminderFailure<bool>(
        HydrationReminderFailureKind.unsupportedPlatform,
      );

  @override
  Future<HydrationReminderResult<HydrationNotificationPermissionSnapshot>>
  requestPermission() async =>
      const HydrationReminderFailure<HydrationNotificationPermissionSnapshot>(
        HydrationReminderFailureKind.unsupportedPlatform,
      );

  @override
  Future<HydrationReminderResult<HydrationReminderSchedulingState>>
  saveAndActivateSettings({
    required String ownerUserId,
    required HydrationReminderSettings settings,
    HydrationDailySnapshot? snapshot,
  }) async =>
      const HydrationReminderFailure<HydrationReminderSchedulingState>(
        HydrationReminderFailureKind.unsupportedPlatform,
      );

  @override
  void setDestinationHandler(void Function(String destination)? handler) {}

  @override
  Future<HydrationReminderResult<HydrationReminderSchedulingState>>
  syncHydrationSnapshot({
    required String ownerUserId,
    required HydrationDailySnapshot snapshot,
  }) async =>
      const HydrationReminderFailure<HydrationReminderSchedulingState>(
        HydrationReminderFailureKind.unsupportedPlatform,
      );
}
