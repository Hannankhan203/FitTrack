import 'package:shared_preferences/shared_preferences.dart';

import '../domain/daily_steps_values.dart';
import '../domain/step_tracking_preferences_store.dart';

/// Injectable key-value store backing [LocalStepTrackingPreferencesStore].
abstract interface class StepTrackingPreferenceKeyValueStore {
  Future<Object?> read(String key);

  Future<bool> writeBool(String key, bool value);

  Future<bool> remove(String key);
}

/// Default `shared_preferences` adapter matching FitTrack's existing local
/// preferences storage conventions.
class SharedPreferencesStepTrackingPreferenceKeyValueStore
    implements StepTrackingPreferenceKeyValueStore {
  SharedPreferencesStepTrackingPreferenceKeyValueStore({
    Future<SharedPreferences> Function()? preferencesProvider,
  }) : _preferencesProvider =
           preferencesProvider ?? SharedPreferences.getInstance;

  final Future<SharedPreferences> Function() _preferencesProvider;

  @override
  Future<Object?> read(String key) async =>
      (await _preferencesProvider()).get(key);

  @override
  Future<bool> writeBool(String key, bool value) async =>
      (await _preferencesProvider()).setBool(key, value);

  @override
  Future<bool> remove(String key) async =>
      (await _preferencesProvider()).remove(key);
}

/// Owner-scoped local opt-in store for automatic step tracking.
///
/// Each account receives its own key under [keyPrefix]. Clearing one account
/// removes only that key and never calls `SharedPreferences.clear()`.
class LocalStepTrackingPreferencesStore
    implements StepTrackingPreferencesStore {
  LocalStepTrackingPreferencesStore({
    StepTrackingPreferenceKeyValueStore? store,
  }) : _store = store ?? SharedPreferencesStepTrackingPreferenceKeyValueStore();

  static const String keyPrefix = 'fittrack.steps.automatic_enabled.v1.';

  final StepTrackingPreferenceKeyValueStore _store;

  static String storageKeyForOwner(String ownerUserId) {
    final validated = stepsUuid(ownerUserId, 'owner_user_id');
    return '$keyPrefix${validated.toLowerCase()}';
  }

  @override
  Future<StepTrackingPreferenceResult<bool>> loadEnabled({
    required String ownerUserId,
  }) async {
    final String key;
    try {
      key = storageKeyForOwner(ownerUserId);
    } on DailyStepsValidationException {
      return const StepTrackingPreferenceFailure(
        StepTrackingPreferenceFailureKind.invalidOwner,
      );
    }

    try {
      final raw = await _store.read(key);
      return StepTrackingPreferenceSuccess(raw == true);
    } on Object {
      return const StepTrackingPreferenceFailure(
        StepTrackingPreferenceFailureKind.storageUnavailable,
      );
    }
  }

  @override
  Future<StepTrackingPreferenceResult<void>> setEnabled({
    required String ownerUserId,
    required bool enabled,
  }) async {
    final String key;
    try {
      key = storageKeyForOwner(ownerUserId);
    } on DailyStepsValidationException {
      return const StepTrackingPreferenceFailure(
        StepTrackingPreferenceFailureKind.invalidOwner,
      );
    }

    try {
      final saved = await _store.writeBool(key, enabled);
      if (!saved) {
        return const StepTrackingPreferenceFailure(
          StepTrackingPreferenceFailureKind.storageUnavailable,
        );
      }
      return const StepTrackingPreferenceSuccess(null);
    } on Object {
      return const StepTrackingPreferenceFailure(
        StepTrackingPreferenceFailureKind.storageUnavailable,
      );
    }
  }

  @override
  Future<StepTrackingPreferenceResult<void>> clear({
    required String ownerUserId,
  }) async {
    final String key;
    try {
      key = storageKeyForOwner(ownerUserId);
    } on DailyStepsValidationException {
      return const StepTrackingPreferenceFailure(
        StepTrackingPreferenceFailureKind.invalidOwner,
      );
    }

    try {
      final removed = await _store.remove(key);
      if (!removed) {
        return const StepTrackingPreferenceFailure(
          StepTrackingPreferenceFailureKind.storageUnavailable,
        );
      }
      return const StepTrackingPreferenceSuccess(null);
    } on Object {
      return const StepTrackingPreferenceFailure(
        StepTrackingPreferenceFailureKind.storageUnavailable,
      );
    }
  }
}
