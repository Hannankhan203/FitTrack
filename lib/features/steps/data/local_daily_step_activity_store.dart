import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../domain/daily_step_activity.dart';
import '../domain/daily_steps_values.dart';

/// Injectable key-value store backing [LocalDailyStepActivityStore].
abstract interface class StepActivityKeyValueStore {
  Future<String?> readString(String key);

  Future<bool> writeString(String key, String value);

  Future<bool> remove(String key);
}

/// Default `shared_preferences` implementation matching existing local step
/// stores in FitTrack.
class SharedPreferencesStepActivityKeyValueStore
    implements StepActivityKeyValueStore {
  SharedPreferencesStepActivityKeyValueStore({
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

enum StepActivityStoreFailureKind {
  invalidOwner,
  invalidData,
  corruptStorage,
  storageUnavailable,
}

sealed class StepActivityStoreResult<T> {
  const StepActivityStoreResult();
}

final class StepActivityStoreSuccess<T> extends StepActivityStoreResult<T> {
  const StepActivityStoreSuccess(this.value);
  final T value;
}

final class StepActivityStoreFailure<T> extends StepActivityStoreResult<T> {
  const StepActivityStoreFailure(this.kind);
  final StepActivityStoreFailureKind kind;
}

/// Owner-scoped local store for derived hourly step activity and estimated
/// walking time.
///
/// Strictly partitions accounts under [keyPrefix] (`<prefix><lowercase_uuid>`),
/// serializes read-modify-write operations per owner, and fails closed on
/// corrupt, incompatible, or foreign-owner persisted payloads without exposing
/// cross-account data.
class LocalDailyStepActivityStore {
  LocalDailyStepActivityStore({
    StepActivityKeyValueStore? store,
    int maxStoredDays = defaultMaxStoredDays,
  }) : _store = store ?? SharedPreferencesStepActivityKeyValueStore(),
       _maxStoredDays = _validateMaxStoredDays(maxStoredDays);

  static const String keyPrefix = 'fittrack.steps.hourly_activity.v1.';
  static const int currentEnvelopeSchemaVersion = 1;
  static const int defaultMaxStoredDays = 90;

  final StepActivityKeyValueStore _store;
  final int _maxStoredDays;
  final Map<String, Future<void>> _ownerLocks = <String, Future<void>>{};

  static int _validateMaxStoredDays(int value) {
    if (value < 1) {
      throw ArgumentError.value(value, 'maxStoredDays', 'Must be at least 1.');
    }
    return value;
  }

  static String storageKeyForOwner(String ownerUserId) {
    final validated = stepsUuid(ownerUserId.trim(), 'owner_user_id');
    return '$keyPrefix${validated.toLowerCase()}';
  }

  static String _canonicalOwner(String ownerUserId) =>
      stepsUuid(ownerUserId.trim(), 'owner_user_id').toLowerCase();

  Future<StepActivityStoreResult<DailyStepActivity?>> loadForDate({
    required String ownerUserId,
    required DateTime calendarDate,
  }) async {
    final String canonicalOwner;
    final String key;
    final DateTime date;
    try {
      canonicalOwner = _canonicalOwner(ownerUserId);
      key = '$keyPrefix$canonicalOwner';
      date = stepsCalendarDate(calendarDate);
    } on DailyStepsValidationException {
      return const StepActivityStoreFailure(
        StepActivityStoreFailureKind.invalidOwner,
      );
    }

    return _runSerialized(canonicalOwner, () async {
      final loaded = await _loadEnvelopeUnlocked(
        canonicalOwner: canonicalOwner,
        key: key,
      );
      return switch (loaded) {
        StepActivityStoreFailure<Map<DateTime, DailyStepActivity>>(
          :final kind,
        ) =>
          StepActivityStoreFailure(kind),
        StepActivityStoreSuccess<Map<DateTime, DailyStepActivity>>(
          :final value,
        ) =>
          StepActivityStoreSuccess(value[date]),
      };
    });
  }

  Future<StepActivityStoreResult<Map<DateTime, DailyStepActivity>>>
  loadAllForOwner({required String ownerUserId}) async {
    final String canonicalOwner;
    final String key;
    try {
      canonicalOwner = _canonicalOwner(ownerUserId);
      key = '$keyPrefix$canonicalOwner';
    } on DailyStepsValidationException {
      return const StepActivityStoreFailure(
        StepActivityStoreFailureKind.invalidOwner,
      );
    }

    return _runSerialized(
      canonicalOwner,
      () => _loadEnvelopeUnlocked(canonicalOwner: canonicalOwner, key: key),
    );
  }

  Future<StepActivityStoreResult<void>> save(DailyStepActivity activity) async {
    final String canonicalOwner;
    final String key;
    try {
      canonicalOwner = _canonicalOwner(activity.ownerUserId);
      key = '$keyPrefix$canonicalOwner';
    } on DailyStepsValidationException {
      return const StepActivityStoreFailure(
        StepActivityStoreFailureKind.invalidOwner,
      );
    }

    return _runSerialized(canonicalOwner, () async {
      final loaded = await _loadEnvelopeUnlocked(
        canonicalOwner: canonicalOwner,
        key: key,
      );
      final Map<DateTime, DailyStepActivity> nextMap;
      switch (loaded) {
        case StepActivityStoreSuccess<Map<DateTime, DailyStepActivity>>(
          :final value,
        ):
          nextMap = Map<DateTime, DailyStepActivity>.of(value);
        case StepActivityStoreFailure<Map<DateTime, DailyStepActivity>>(
          :final kind,
        ):
          return StepActivityStoreFailure(kind);
      }

      nextMap[activity.calendarDate] = activity;

      // Retain only the newest _maxStoredDays calendar dates to bound storage.
      if (nextMap.length > _maxStoredDays) {
        final sortedDates = nextMap.keys.toList()..sort();
        final overflow = sortedDates.length - _maxStoredDays;
        for (var i = 0; i < overflow; i++) {
          nextMap.remove(sortedDates[i]);
        }
      }

      final String encoded;
      try {
        encoded = jsonEncode(<String, Object?>{
          'schema_version': currentEnvelopeSchemaVersion,
          'owner_user_id': canonicalOwner,
          'days': <String, Object?>{
            for (final entry in nextMap.entries)
              formatStepsDate(entry.key): entry.value.toJson(),
          },
        });
      } on Object {
        return const StepActivityStoreFailure(
          StepActivityStoreFailureKind.invalidData,
        );
      }

      try {
        final ok = await _store.writeString(key, encoded);
        return ok
            ? const StepActivityStoreSuccess(null)
            : const StepActivityStoreFailure(
                StepActivityStoreFailureKind.storageUnavailable,
              );
      } on Object {
        return const StepActivityStoreFailure(
          StepActivityStoreFailureKind.storageUnavailable,
        );
      }
    });
  }

  Future<StepActivityStoreResult<void>> clearOwner({
    required String ownerUserId,
  }) async {
    final String canonicalOwner;
    final String key;
    try {
      canonicalOwner = _canonicalOwner(ownerUserId);
      key = '$keyPrefix$canonicalOwner';
    } on DailyStepsValidationException {
      return const StepActivityStoreFailure(
        StepActivityStoreFailureKind.invalidOwner,
      );
    }

    return _runSerialized(canonicalOwner, () async {
      try {
        final ok = await _store.remove(key);
        return ok
            ? const StepActivityStoreSuccess(null)
            : const StepActivityStoreFailure(
                StepActivityStoreFailureKind.storageUnavailable,
              );
      } on Object {
        return const StepActivityStoreFailure(
          StepActivityStoreFailureKind.storageUnavailable,
        );
      }
    });
  }

  Future<StepActivityStoreResult<Map<DateTime, DailyStepActivity>>>
  _loadEnvelopeUnlocked({
    required String canonicalOwner,
    required String key,
  }) async {
    final String? raw;
    try {
      raw = await _store.readString(key);
    } on Object {
      return const StepActivityStoreFailure(
        StepActivityStoreFailureKind.storageUnavailable,
      );
    }

    if (raw == null || raw.trim().isEmpty) {
      return const StepActivityStoreSuccess(<DateTime, DailyStepActivity>{});
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return const StepActivityStoreFailure(
        StepActivityStoreFailureKind.corruptStorage,
      );
    }

    if (decoded is! Map<Object?, Object?>) {
      return const StepActivityStoreFailure(
        StepActivityStoreFailureKind.corruptStorage,
      );
    }

    final version = decoded['schema_version'];
    if (version is! int || version != currentEnvelopeSchemaVersion) {
      return const StepActivityStoreFailure(
        StepActivityStoreFailureKind.corruptStorage,
      );
    }

    final ownerRaw = decoded['owner_user_id'];
    if (ownerRaw is! String) {
      return const StepActivityStoreFailure(
        StepActivityStoreFailureKind.corruptStorage,
      );
    }
    final String storedOwner;
    try {
      storedOwner = _canonicalOwner(ownerRaw);
    } on DailyStepsValidationException {
      return const StepActivityStoreFailure(
        StepActivityStoreFailureKind.corruptStorage,
      );
    }
    if (storedOwner != canonicalOwner) {
      return const StepActivityStoreFailure(
        StepActivityStoreFailureKind.corruptStorage,
      );
    }

    final rawDays = decoded['days'];
    if (rawDays is! Map<Object?, Object?>) {
      return const StepActivityStoreFailure(
        StepActivityStoreFailureKind.corruptStorage,
      );
    }

    final parsed = <DateTime, DailyStepActivity>{};
    for (final entry in rawDays.entries) {
      final dateKey = entry.key;
      if (dateKey is! String) {
        return const StepActivityStoreFailure(
          StepActivityStoreFailureKind.corruptStorage,
        );
      }
      final DateTime parsedKey;
      try {
        parsedKey = parseStepsDate(dateKey);
      } on DailyStepsValidationException {
        return const StepActivityStoreFailure(
          StepActivityStoreFailureKind.corruptStorage,
        );
      }
      final activity = DailyStepActivity.tryFromJson(
        entry.value,
        expectedOwnerUserId: canonicalOwner,
      );
      if (activity == null || activity.calendarDate != parsedKey) {
        return const StepActivityStoreFailure(
          StepActivityStoreFailureKind.corruptStorage,
        );
      }
      parsed[parsedKey] = activity;
    }

    return StepActivityStoreSuccess(
      Map<DateTime, DailyStepActivity>.unmodifiable(parsed),
    );
  }

  Future<T> _runSerialized<T>(
    String canonicalOwner,
    Future<T> Function() action,
  ) {
    final previous = _ownerLocks[canonicalOwner] ?? Future<void>.value();
    final completer = Completer<void>();
    _ownerLocks[canonicalOwner] = completer.future;

    return previous.catchError((Object _) {}).then((_) async {
      try {
        return await action();
      } finally {
        completer.complete();
        if (identical(_ownerLocks[canonicalOwner], completer.future)) {
          _ownerLocks.remove(canonicalOwner);
        }
      }
    });
  }
}
