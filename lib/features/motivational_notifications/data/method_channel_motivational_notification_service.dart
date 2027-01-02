import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../domain/motivational_notification_repository.dart';
import '../domain/motivational_notification_settings.dart';

/// MethodChannel implementation of [MotivationalNotificationRepository] backed
/// by native Android `MotivationalNotificationChannelHandler`.
///
/// Uses the dedicated channel [methodChannelName]
/// (`com.example.fittrack/motivational_notification`) independently of Steps,
/// Hydration, Nutrition, and Workout channels. Never auto-prompts OS
/// notification permissions.
class MethodChannelMotivationalNotificationService
    implements MotivationalNotificationRepository {
  MethodChannelMotivationalNotificationService({
    MethodChannel? methodChannel,
    this._isAndroidOverride,
  }) : _methodChannel = methodChannel ?? const MethodChannel(methodChannelName);

  static const String methodChannelName =
      'com.example.fittrack/motivational_notification';

  static const String methodActivateOwner = 'activateOwner';
  static const String methodSignOut = 'signOut';
  static const String methodGetState = 'getState';
  static const String methodSaveSettings = 'saveSettings';
  static const String methodRequestPermission = 'requestPermission';
  static const String methodOpenNotificationSettings =
      'openNotificationSettings';
  static const String methodConsumePendingDestination =
      'consumePendingDestination';
  static const String methodOnOpenDestination = 'onOpenDestination';

  static const String argOwnerUserId = 'ownerUserId';

  static const String errorInvalidArguments = 'invalid_arguments';
  static const String errorInvalidOwner = 'invalid_owner';
  static const String errorOwnerMismatch = 'owner_mismatch';
  static const String errorInvalidSettings = 'invalid_settings';
  static const String errorSchedulingFailed = 'scheduling_failed';
  static const String errorStorageError = 'storage_error';

  final MethodChannel _methodChannel;
  final bool? _isAndroidOverride;
  void Function(MotivationalNotificationDestination destination)?
  _destinationHandler;
  bool _channelHandlerAttached = false;

  bool get _isAndroid =>
      _isAndroidOverride ??
      (!kIsWeb && defaultTargetPlatform == TargetPlatform.android);

  @override
  bool get isSupported => _isAndroid;

  @override
  void setDestinationHandler(
    void Function(MotivationalNotificationDestination destination)? handler,
  ) {
    _destinationHandler = handler;
    if (!_isAndroid) return;
    if (handler == null) {
      if (_channelHandlerAttached) {
        _methodChannel.setMethodCallHandler(null);
        _channelHandlerAttached = false;
      }
      return;
    }
    if (_channelHandlerAttached) return;
    _channelHandlerAttached = true;
    _methodChannel.setMethodCallHandler((call) async {
      if (call.method != methodOnOpenDestination) return;
      final parsed = MotivationalNotificationDestination.fromChannelValue(
        call.arguments,
      );
      if (parsed != null && parsed.isMotivation) {
        _destinationHandler?.call(parsed);
      }
    });
  }

  @override
  Future<MotivationalNotificationDestination?>
  consumePendingDestination() async {
    if (!_isAndroid) return null;
    try {
      final raw = await _methodChannel.invokeMethod<Object?>(
        methodConsumePendingDestination,
      );
      final parsed = MotivationalNotificationDestination.fromChannelValue(raw);
      return (parsed != null && parsed.isMotivation) ? parsed : null;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  @override
  Future<MotivationalNotificationResult<MotivationalNotificationState>>
  activateOwner(String ownerUserId) async {
    if (!_isAndroid) {
      return const MotivationalNotificationFailure<
        MotivationalNotificationState
      >(MotivationalNotificationFailureKind.unsupportedPlatform);
    }
    final normalizedOwner = normalizeMotivationalNotificationOwner(ownerUserId);
    if (normalizedOwner == null) {
      return const MotivationalNotificationFailure<
        MotivationalNotificationState
      >(MotivationalNotificationFailureKind.invalidOwner);
    }
    return _invokeStateMethod(
      methodActivateOwner,
      arguments: <String, Object?>{argOwnerUserId: normalizedOwner},
    );
  }

  @override
  Future<MotivationalNotificationResult<MotivationalNotificationState>>
  signOut() async {
    if (!_isAndroid) {
      return const MotivationalNotificationFailure<
        MotivationalNotificationState
      >(MotivationalNotificationFailureKind.unsupportedPlatform);
    }
    return _invokeStateMethod(methodSignOut);
  }

  @override
  Future<MotivationalNotificationResult<MotivationalNotificationState>>
  getState({String? ownerUserId}) async {
    if (!_isAndroid) {
      return const MotivationalNotificationFailure<
        MotivationalNotificationState
      >(MotivationalNotificationFailureKind.unsupportedPlatform);
    }
    if (ownerUserId != null) {
      final normalizedOwner = normalizeMotivationalNotificationOwner(
        ownerUserId,
      );
      if (normalizedOwner == null) {
        return const MotivationalNotificationFailure<
          MotivationalNotificationState
        >(MotivationalNotificationFailureKind.invalidOwner);
      }
      return _invokeStateMethod(
        methodGetState,
        arguments: <String, Object?>{argOwnerUserId: normalizedOwner},
      );
    }
    return _invokeStateMethod(methodGetState);
  }

  @override
  Future<MotivationalNotificationResult<MotivationalNotificationState>>
  saveSettings({
    required String ownerUserId,
    required MotivationalNotificationSettings settings,
  }) async {
    if (!_isAndroid) {
      return const MotivationalNotificationFailure<
        MotivationalNotificationState
      >(MotivationalNotificationFailureKind.unsupportedPlatform);
    }
    final normalizedOwner = normalizeMotivationalNotificationOwner(ownerUserId);
    if (normalizedOwner == null) {
      return const MotivationalNotificationFailure<
        MotivationalNotificationState
      >(MotivationalNotificationFailureKind.invalidOwner);
    }
    final validationErrors = settings.validate();
    if (validationErrors.isNotEmpty) {
      return MotivationalNotificationFailure<MotivationalNotificationState>(
        MotivationalNotificationFailureKind.invalidSettings,
        validationErrors: validationErrors,
        errorCode: errorInvalidSettings,
      );
    }
    return _invokeStateMethod(
      methodSaveSettings,
      arguments: settings.toSaveArguments(ownerUserId: normalizedOwner),
    );
  }

  @override
  Future<
    MotivationalNotificationResult<MotivationalNotificationPermissionSnapshot>
  >
  requestPermission() async {
    if (!_isAndroid) {
      return const MotivationalNotificationFailure<
        MotivationalNotificationPermissionSnapshot
      >(MotivationalNotificationFailureKind.unsupportedPlatform);
    }
    try {
      final raw = await _methodChannel.invokeMethod<Object?>(
        methodRequestPermission,
      );
      final parsed = MotivationalNotificationPermissionSnapshot.fromChannelMap(
        raw,
      );
      if (parsed == null) {
        return const MotivationalNotificationFailure<
          MotivationalNotificationPermissionSnapshot
        >(
          MotivationalNotificationFailureKind.unexpected,
          message: 'Malformed motivational notification permission payload.',
        );
      }
      return MotivationalNotificationSuccess<
        MotivationalNotificationPermissionSnapshot
      >(parsed);
    } on MissingPluginException {
      return const MotivationalNotificationFailure<
        MotivationalNotificationPermissionSnapshot
      >(MotivationalNotificationFailureKind.unavailable);
    } on PlatformException catch (error) {
      return _mapPlatformException<MotivationalNotificationPermissionSnapshot>(
        error,
      );
    }
  }

  @override
  Future<MotivationalNotificationResult<bool>>
  openNotificationSettings() async {
    if (!_isAndroid) {
      return const MotivationalNotificationFailure<bool>(
        MotivationalNotificationFailureKind.unsupportedPlatform,
      );
    }
    try {
      final opened = await _methodChannel.invokeMethod<Object?>(
        methodOpenNotificationSettings,
      );
      if (opened is! bool) {
        return const MotivationalNotificationFailure<bool>(
          MotivationalNotificationFailureKind.unexpected,
          message: 'Malformed openNotificationSettings response.',
        );
      }
      return MotivationalNotificationSuccess<bool>(opened);
    } on MissingPluginException {
      return const MotivationalNotificationFailure<bool>(
        MotivationalNotificationFailureKind.unavailable,
      );
    } on PlatformException catch (error) {
      return _mapPlatformException<bool>(error);
    }
  }

  Future<MotivationalNotificationResult<MotivationalNotificationState>>
  _invokeStateMethod(String method, {Map<String, Object?>? arguments}) async {
    try {
      final raw = arguments == null
          ? await _methodChannel.invokeMethod<Object?>(method)
          : await _methodChannel.invokeMethod<Object?>(method, arguments);
      final parsed = MotivationalNotificationState.fromChannelMap(raw);
      if (parsed == null) {
        return const MotivationalNotificationFailure<
          MotivationalNotificationState
        >(
          MotivationalNotificationFailureKind.unexpected,
          message: 'Malformed motivational notification state payload.',
        );
      }
      return MotivationalNotificationSuccess<MotivationalNotificationState>(
        parsed,
      );
    } on MissingPluginException {
      return const MotivationalNotificationFailure<
        MotivationalNotificationState
      >(MotivationalNotificationFailureKind.unavailable);
    } on PlatformException catch (error) {
      return _mapPlatformException<MotivationalNotificationState>(error);
    }
  }

  MotivationalNotificationFailure<T> _mapPlatformException<T>(
    PlatformException error,
  ) {
    final details = error.details is Map<Object?, Object?>
        ? error.details! as Map<Object?, Object?>
        : null;
    final storeStatus = details?['storeStatus'] is String
        ? (details!['storeStatus']! as String).trim()
        : null;
    final validationErrors = _parseValidationErrors(
      details?['validationErrors'],
    );
    final embeddedState = details == null
        ? null
        : MotivationalNotificationState.fromChannelMap(details);
    final kind = switch (error.code) {
      errorInvalidArguments =>
        MotivationalNotificationFailureKind.invalidArguments,
      errorInvalidOwner => MotivationalNotificationFailureKind.invalidOwner,
      errorOwnerMismatch => MotivationalNotificationFailureKind.ownerMismatch,
      errorInvalidSettings =>
        MotivationalNotificationFailureKind.invalidSettings,
      errorSchedulingFailed =>
        MotivationalNotificationFailureKind.schedulingFailed,
      errorStorageError => MotivationalNotificationFailureKind.storageError,
      _ => MotivationalNotificationFailureKind.unexpected,
    };
    return MotivationalNotificationFailure<T>(
      kind,
      state: embeddedState,
      validationErrors: validationErrors,
      storeStatus: storeStatus == null || storeStatus.isEmpty
          ? null
          : storeStatus,
      errorCode: error.code,
      message: error.message,
    );
  }

  List<MotivationalSettingsValidationError> _parseValidationErrors(
    Object? raw,
  ) {
    if (raw is! List<Object?>) {
      return const <MotivationalSettingsValidationError>[];
    }
    final parsed = <MotivationalSettingsValidationError>[];
    for (final item in raw) {
      final value = MotivationalSettingsValidationError.fromId(item);
      if (value != null && !parsed.contains(value)) {
        parsed.add(value);
      }
    }
    return List<MotivationalSettingsValidationError>.unmodifiable(parsed);
  }
}

/// Safe fallback repository used on unsupported platforms or when native
/// motivational notification plumbing is unavailable.
class UnavailableMotivationalNotificationRepository
    implements MotivationalNotificationRepository {
  const UnavailableMotivationalNotificationRepository();

  @override
  bool get isSupported => false;

  @override
  Future<MotivationalNotificationResult<MotivationalNotificationState>>
  activateOwner(String ownerUserId) async =>
      const MotivationalNotificationFailure<MotivationalNotificationState>(
        MotivationalNotificationFailureKind.unsupportedPlatform,
      );

  @override
  Future<MotivationalNotificationResult<MotivationalNotificationState>>
  signOut() async =>
      const MotivationalNotificationFailure<MotivationalNotificationState>(
        MotivationalNotificationFailureKind.unsupportedPlatform,
      );

  @override
  Future<MotivationalNotificationResult<MotivationalNotificationState>>
  getState({String? ownerUserId}) async =>
      const MotivationalNotificationFailure<MotivationalNotificationState>(
        MotivationalNotificationFailureKind.unsupportedPlatform,
      );

  @override
  Future<MotivationalNotificationResult<MotivationalNotificationState>>
  saveSettings({
    required String ownerUserId,
    required MotivationalNotificationSettings settings,
  }) async =>
      const MotivationalNotificationFailure<MotivationalNotificationState>(
        MotivationalNotificationFailureKind.unsupportedPlatform,
      );

  @override
  Future<
    MotivationalNotificationResult<MotivationalNotificationPermissionSnapshot>
  >
  requestPermission() async =>
      const MotivationalNotificationFailure<
        MotivationalNotificationPermissionSnapshot
      >(MotivationalNotificationFailureKind.unsupportedPlatform);

  @override
  Future<MotivationalNotificationResult<bool>>
  openNotificationSettings() async =>
      const MotivationalNotificationFailure<bool>(
        MotivationalNotificationFailureKind.unsupportedPlatform,
      );

  @override
  Future<MotivationalNotificationDestination?>
  consumePendingDestination() async => null;

  @override
  void setDestinationHandler(
    void Function(MotivationalNotificationDestination destination)? handler,
  ) {}
}
