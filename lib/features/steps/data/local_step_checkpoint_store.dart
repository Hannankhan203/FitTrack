import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../domain/daily_step_checkpoint.dart';
import '../domain/daily_steps_values.dart';
import '../domain/step_checkpoint_store.dart';

/// Injectable string key-value store backing [LocalStepCheckpointStore].
abstract interface class StepCheckpointKeyValueStore {
  Future<String?> readString(String key);

  Future<bool> writeString(String key, String value);

  Future<bool> remove(String key);
}

/// Default `shared_preferences` implementation matching existing settings
/// store patterns in FitTrack.
class SharedPreferencesStepCheckpointKeyValueStore
    implements StepCheckpointKeyValueStore {
  SharedPreferencesStepCheckpointKeyValueStore({
    Future<SharedPreferences> Function()? preferencesProvider,
  }) : _preferencesProvider =
           preferencesProvider ?? SharedPreferences.getInstance;

  final Future<SharedPreferences> Function() _preferencesProvider;

  @override
  Future<String?> readString(String key) async =>
      (await _preferencesProvider()).getString(key);

  @override
  Future<bool> writeString(String key, String value) async =>
      (await _preferencesProvider()).setString(key, value);

  @override
  Future<bool> remove(String key) async =>
      (await _preferencesProvider()).remove(key);
}

/// Owner-scoped local step checkpoint store backed by [SharedPreferences].
///
/// Each account receives its own dedicated key under [keyPrefix]. Clearing one
/// account removes only that account's checkpoint key and never clears
/// unrelated application preferences or other accounts' checkpoints.
class LocalStepCheckpointStore implements StepCheckpointStore {
  LocalStepCheckpointStore({StepCheckpointKeyValueStore? store})
    : _store = store ?? SharedPreferencesStepCheckpointKeyValueStore();

  static const String keyPrefix = 'fittrack.steps.automatic_checkpoint.v1.';

  final StepCheckpointKeyValueStore _store;

  static String storageKeyForOwner(String ownerUserId) {
    final validated = stepsUuid(ownerUserId, 'owner_user_id');
    return '$keyPrefix${validated.toLowerCase()}';
  }

  @override
  Future<StepCheckpointStoreResult<DailyStepCheckpoint?>> load({
    required String ownerUserId,
  }) async {
    final String key;
    try {
      key = storageKeyForOwner(ownerUserId);
    } on DailyStepsValidationException {
      return const StepCheckpointStoreFailure(
        StepCheckpointStoreFailureKind.invalidOwner,
      );
    }

    final String? raw;
    try {
      raw = await _store.readString(key);
    } on Object {
      return const StepCheckpointStoreFailure(
        StepCheckpointStoreFailureKind.storageUnavailable,
      );
    }

    if (raw == null || raw.trim().isEmpty) {
      return const StepCheckpointStoreSuccess(null);
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return const StepCheckpointStoreSuccess(null);
    }

    final checkpoint = DailyStepCheckpoint.tryFromJson(
      decoded,
      expectedOwnerUserId: ownerUserId,
    );
    return StepCheckpointStoreSuccess(checkpoint);
  }

  @override
  Future<StepCheckpointStoreResult<void>> save(
    DailyStepCheckpoint checkpoint,
  ) async {
    final String key;
    final String encoded;
    try {
      key = storageKeyForOwner(checkpoint.ownerUserId);
      encoded = jsonEncode(checkpoint.toJson());
    } on Object {
      return const StepCheckpointStoreFailure(
        StepCheckpointStoreFailureKind.invalidData,
      );
    }

    try {
      final persisted = await _store.writeString(key, encoded);
      if (!persisted) {
        return const StepCheckpointStoreFailure(
          StepCheckpointStoreFailureKind.storageUnavailable,
        );
      }
      return const StepCheckpointStoreSuccess(null);
    } on Object {
      return const StepCheckpointStoreFailure(
        StepCheckpointStoreFailureKind.storageUnavailable,
      );
    }
  }

  @override
  Future<StepCheckpointStoreResult<DailyStepCheckpoint>> update({
    required String ownerUserId,
    required DailyStepCheckpoint Function(DailyStepCheckpoint? existing)
    transform,
  }) async {
    final loaded = await load(ownerUserId: ownerUserId);
    switch (loaded) {
      case StepCheckpointStoreFailure<DailyStepCheckpoint?>(:final kind):
        return StepCheckpointStoreFailure(kind);
      case StepCheckpointStoreSuccess<DailyStepCheckpoint?>(:final value):
        final DailyStepCheckpoint next;
        try {
          next = transform(value);
        } on Object {
          return const StepCheckpointStoreFailure(
            StepCheckpointStoreFailureKind.invalidData,
          );
        }
        if (next.ownerUserId.toLowerCase() != ownerUserId.toLowerCase()) {
          return const StepCheckpointStoreFailure(
            StepCheckpointStoreFailureKind.invalidOwner,
          );
        }
        final saved = await save(next);
        return switch (saved) {
          StepCheckpointStoreSuccess<void>() => StepCheckpointStoreSuccess(
            next,
          ),
          StepCheckpointStoreFailure<void>(:final kind) =>
            StepCheckpointStoreFailure(kind),
        };
    }
  }

  @override
  Future<StepCheckpointStoreResult<void>> clear({
    required String ownerUserId,
  }) async {
    final String key;
    try {
      key = storageKeyForOwner(ownerUserId);
    } on DailyStepsValidationException {
      return const StepCheckpointStoreFailure(
        StepCheckpointStoreFailureKind.invalidOwner,
      );
    }

    try {
      final removed = await _store.remove(key);
      if (!removed) {
        return const StepCheckpointStoreFailure(
          StepCheckpointStoreFailureKind.storageUnavailable,
        );
      }
      return const StepCheckpointStoreSuccess(null);
    } on Object {
      return const StepCheckpointStoreFailure(
        StepCheckpointStoreFailureKind.storageUnavailable,
      );
    }
  }
}
