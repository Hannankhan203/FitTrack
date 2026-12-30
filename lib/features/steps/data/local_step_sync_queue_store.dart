import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../domain/daily_steps_values.dart';
import '../domain/pending_step_sync_batch.dart';
import '../domain/step_sync_queue_store.dart';

/// Injectable string key-value store backing [LocalStepSyncQueueStore].
abstract interface class StepSyncQueueKeyValueStore {
  Future<String?> readString(String key);

  Future<bool> writeString(String key, String value);

  Future<bool> remove(String key);
}

/// Default `shared_preferences` adapter matching existing local stores in
/// FitTrack.
class SharedPreferencesStepSyncQueueKeyValueStore
    implements StepSyncQueueKeyValueStore {
  SharedPreferencesStepSyncQueueKeyValueStore({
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

/// Owner-scoped durable pending step synchronization queue backed by
/// [SharedPreferences].
///
/// Each account is persisted under its own dedicated key under [keyPrefix]
/// (`fittrack.steps.sync_queue.v1.<canonical_owner_uuid>`). Batches are stored
/// sorted chronologically ascending by calendar date and coalesced by
/// `(ownerUserId, calendarDate)`.
///
/// Safety guarantees:
/// - Per-owner async serialization prevents lost updates across overlapping
///   read-modify-write operations.
/// - Capacity limits fail explicitly with
///   [StepSyncQueueStoreFailureKind.capacityExceeded] and never silently drop
///   unsynchronized dates.
/// - Unreadable or corrupted envelopes, malformed or unidentifiable batch
///   entries, and foreign-owner entries inside an owner's envelope fail closed
///   with [StepSyncQueueStoreFailureKind.corruptStorage] without exposing
///   foreign data or modifying/deleting the stored JSON.
class LocalStepSyncQueueStore implements StepSyncQueueStore {
  LocalStepSyncQueueStore({
    StepSyncQueueKeyValueStore? store,
    int maxPendingBatches = defaultMaxPendingBatches,
  }) : _store = store ?? SharedPreferencesStepSyncQueueKeyValueStore(),
       _maxPendingBatches = _validateMaxPendingBatches(maxPendingBatches);

  static const String keyPrefix = 'fittrack.steps.sync_queue.v1.';
  static const int currentEnvelopeSchemaVersion = 1;
  static const int defaultMaxPendingBatches = 90;

  final StepSyncQueueKeyValueStore _store;
  final int _maxPendingBatches;
  final Map<String, Future<void>> _ownerLocks = <String, Future<void>>{};

  @override
  int get maxPendingBatches => _maxPendingBatches;

  static int _validateMaxPendingBatches(int value) {
    if (value < 1) {
      throw ArgumentError.value(
        value,
        'maxPendingBatches',
        'Must be at least 1.',
      );
    }
    return value;
  }

  static String storageKeyForOwner(String ownerUserId) {
    final validated = stepsUuid(ownerUserId.trim(), 'owner_user_id');
    return '$keyPrefix${validated.toLowerCase()}';
  }

  static String _canonicalOwner(String ownerUserId) =>
      stepsUuid(ownerUserId.trim(), 'owner_user_id').toLowerCase();

  @override
  Future<StepSyncQueueStoreResult<List<PendingStepSyncBatch>>> load({
    required String ownerUserId,
  }) async {
    final String canonicalOwner;
    final String key;
    try {
      canonicalOwner = _canonicalOwner(ownerUserId);
      key = '$keyPrefix$canonicalOwner';
    } on DailyStepsValidationException {
      return const StepSyncQueueStoreFailure(
        StepSyncQueueStoreFailureKind.invalidOwner,
      );
    }

    return _runSerialized(
      canonicalOwner,
      () => _loadUnlocked(canonicalOwner: canonicalOwner, key: key),
    );
  }

  @override
  Future<StepSyncQueueStoreResult<List<PendingStepSyncBatch>>> saveAll({
    required String ownerUserId,
    required List<PendingStepSyncBatch> batches,
  }) async {
    final String canonicalOwner;
    final String key;
    try {
      canonicalOwner = _canonicalOwner(ownerUserId);
      key = '$keyPrefix$canonicalOwner';
    } on DailyStepsValidationException {
      return const StepSyncQueueStoreFailure(
        StepSyncQueueStoreFailureKind.invalidOwner,
      );
    }

    return _runSerialized(canonicalOwner, () async {
      final existing = await _loadUnlocked(
        canonicalOwner: canonicalOwner,
        key: key,
      );
      if (existing case StepSyncQueueStoreFailure<List<PendingStepSyncBatch>>(
        :final kind,
      )) {
        return StepSyncQueueStoreFailure(kind);
      }
      return _writeUnlocked(
        canonicalOwner: canonicalOwner,
        key: key,
        batches: batches,
      );
    });
  }

  @override
  Future<StepSyncQueueStoreResult<PendingStepSyncBatch>> enqueueOrCoalesce({
    required PendingStepSyncBatch batch,
  }) async {
    final String canonicalOwner;
    final String key;
    try {
      canonicalOwner = _canonicalOwner(batch.ownerUserId);
      key = '$keyPrefix$canonicalOwner';
    } on DailyStepsValidationException {
      return const StepSyncQueueStoreFailure(
        StepSyncQueueStoreFailureKind.invalidOwner,
      );
    }

    return _runSerialized(canonicalOwner, () async {
      final loaded = await _loadUnlocked(
        canonicalOwner: canonicalOwner,
        key: key,
      );
      switch (loaded) {
        case StepSyncQueueStoreFailure<List<PendingStepSyncBatch>>(:final kind):
          return StepSyncQueueStoreFailure(kind);
        case StepSyncQueueStoreSuccess<List<PendingStepSyncBatch>>(
          :final value,
        ):
          final byDate = <DateTime, PendingStepSyncBatch>{
            for (final existing in value) existing.calendarDate: existing,
          };
          final existing = byDate[batch.calendarDate];
          final PendingStepSyncBatch nextBatch;
          if (existing != null) {
            try {
              nextBatch = existing.coalesceWith(batch);
            } on DailyStepsValidationException {
              return const StepSyncQueueStoreFailure(
                StepSyncQueueStoreFailureKind.invalidData,
              );
            }
          } else {
            if (byDate.length >= _maxPendingBatches) {
              return const StepSyncQueueStoreFailure(
                StepSyncQueueStoreFailureKind.capacityExceeded,
              );
            }
            nextBatch = batch;
          }
          byDate[batch.calendarDate] = nextBatch;
          final saved = await _writeUnlocked(
            canonicalOwner: canonicalOwner,
            key: key,
            batches: byDate.values.toList(growable: false),
          );
          return switch (saved) {
            StepSyncQueueStoreSuccess<List<PendingStepSyncBatch>>() =>
              StepSyncQueueStoreSuccess(nextBatch),
            StepSyncQueueStoreFailure<List<PendingStepSyncBatch>>(
              :final kind,
            ) =>
              StepSyncQueueStoreFailure(kind),
          };
      }
    });
  }

  @override
  Future<StepSyncQueueStoreResult<PendingStepSyncBatch?>> updateBatch({
    required String ownerUserId,
    required DateTime calendarDate,
    required PendingStepSyncBatch? Function(PendingStepSyncBatch existing)
    transform,
  }) async {
    final String canonicalOwner;
    final String key;
    final DateTime targetDate;
    try {
      canonicalOwner = _canonicalOwner(ownerUserId);
      key = '$keyPrefix$canonicalOwner';
      targetDate = stepsCalendarDate(calendarDate);
    } on DailyStepsValidationException {
      return const StepSyncQueueStoreFailure(
        StepSyncQueueStoreFailureKind.invalidOwner,
      );
    }

    return _runSerialized(canonicalOwner, () async {
      final loaded = await _loadUnlocked(
        canonicalOwner: canonicalOwner,
        key: key,
      );
      switch (loaded) {
        case StepSyncQueueStoreFailure<List<PendingStepSyncBatch>>(:final kind):
          return StepSyncQueueStoreFailure(kind);
        case StepSyncQueueStoreSuccess<List<PendingStepSyncBatch>>(
          :final value,
        ):
          final byDate = <DateTime, PendingStepSyncBatch>{
            for (final existing in value) existing.calendarDate: existing,
          };
          final existing = byDate[targetDate];
          if (existing == null) {
            return const StepSyncQueueStoreSuccess(null);
          }

          final PendingStepSyncBatch? updated;
          try {
            updated = transform(existing);
          } on Object {
            return const StepSyncQueueStoreFailure(
              StepSyncQueueStoreFailureKind.invalidData,
            );
          }

          if (updated == null) {
            byDate.remove(targetDate);
          } else {
            if (updated.ownerUserId != canonicalOwner) {
              return const StepSyncQueueStoreFailure(
                StepSyncQueueStoreFailureKind.invalidOwner,
              );
            }
            if (updated.calendarDate != targetDate) {
              return const StepSyncQueueStoreFailure(
                StepSyncQueueStoreFailureKind.invalidData,
              );
            }
            byDate[targetDate] = updated;
          }

          final saved = await _writeUnlocked(
            canonicalOwner: canonicalOwner,
            key: key,
            batches: byDate.values.toList(growable: false),
          );
          return switch (saved) {
            StepSyncQueueStoreSuccess<List<PendingStepSyncBatch>>() =>
              StepSyncQueueStoreSuccess(updated),
            StepSyncQueueStoreFailure<List<PendingStepSyncBatch>>(
              :final kind,
            ) =>
              StepSyncQueueStoreFailure(kind),
          };
      }
    });
  }

  @override
  Future<StepSyncQueueStoreResult<bool>> removeBatch({
    required String ownerUserId,
    required DateTime calendarDate,
    String? expectedBatchId,
  }) async {
    final String canonicalOwner;
    final String key;
    final DateTime targetDate;
    try {
      canonicalOwner = _canonicalOwner(ownerUserId);
      key = '$keyPrefix$canonicalOwner';
      targetDate = stepsCalendarDate(calendarDate);
    } on DailyStepsValidationException {
      return const StepSyncQueueStoreFailure(
        StepSyncQueueStoreFailureKind.invalidOwner,
      );
    }

    return _runSerialized(canonicalOwner, () async {
      final loaded = await _loadUnlocked(
        canonicalOwner: canonicalOwner,
        key: key,
      );
      switch (loaded) {
        case StepSyncQueueStoreFailure<List<PendingStepSyncBatch>>(:final kind):
          return StepSyncQueueStoreFailure(kind);
        case StepSyncQueueStoreSuccess<List<PendingStepSyncBatch>>(
          :final value,
        ):
          final byDate = <DateTime, PendingStepSyncBatch>{
            for (final existing in value) existing.calendarDate: existing,
          };
          final existing = byDate[targetDate];
          if (existing == null) {
            return const StepSyncQueueStoreSuccess(false);
          }
          if (expectedBatchId != null && existing.batchId != expectedBatchId) {
            return const StepSyncQueueStoreSuccess(false);
          }
          byDate.remove(targetDate);
          final saved = await _writeUnlocked(
            canonicalOwner: canonicalOwner,
            key: key,
            batches: byDate.values.toList(growable: false),
          );
          return switch (saved) {
            StepSyncQueueStoreSuccess<List<PendingStepSyncBatch>>() =>
              const StepSyncQueueStoreSuccess(true),
            StepSyncQueueStoreFailure<List<PendingStepSyncBatch>>(
              :final kind,
            ) =>
              StepSyncQueueStoreFailure(kind),
          };
      }
    });
  }

  @override
  Future<StepSyncQueueStoreResult<void>> clear({
    required String ownerUserId,
  }) async {
    final String canonicalOwner;
    final String key;
    try {
      canonicalOwner = _canonicalOwner(ownerUserId);
      key = '$keyPrefix$canonicalOwner';
    } on DailyStepsValidationException {
      return const StepSyncQueueStoreFailure(
        StepSyncQueueStoreFailureKind.invalidOwner,
      );
    }

    return _runSerialized(canonicalOwner, () async {
      try {
        final removed = await _store.remove(key);
        if (!removed) {
          return const StepSyncQueueStoreFailure(
            StepSyncQueueStoreFailureKind.storageUnavailable,
          );
        }
        return const StepSyncQueueStoreSuccess(null);
      } on Object {
        return const StepSyncQueueStoreFailure(
          StepSyncQueueStoreFailureKind.storageUnavailable,
        );
      }
    });
  }

  Future<StepSyncQueueStoreResult<List<PendingStepSyncBatch>>> _loadUnlocked({
    required String canonicalOwner,
    required String key,
  }) async {
    final String? raw;
    try {
      raw = await _store.readString(key);
    } on Object {
      return const StepSyncQueueStoreFailure(
        StepSyncQueueStoreFailureKind.storageUnavailable,
      );
    }

    if (raw == null || raw.trim().isEmpty) {
      return const StepSyncQueueStoreSuccess(<PendingStepSyncBatch>[]);
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return const StepSyncQueueStoreFailure(
        StepSyncQueueStoreFailureKind.corruptStorage,
      );
    }

    if (decoded is! Map<Object?, Object?>) {
      return const StepSyncQueueStoreFailure(
        StepSyncQueueStoreFailureKind.corruptStorage,
      );
    }

    final envelopeVersion = decoded['schema_version'];
    if (envelopeVersion is! int ||
        envelopeVersion != currentEnvelopeSchemaVersion) {
      return const StepSyncQueueStoreFailure(
        StepSyncQueueStoreFailureKind.corruptStorage,
      );
    }

    final envelopeOwnerRaw = decoded['owner_user_id'];
    if (envelopeOwnerRaw is! String) {
      return const StepSyncQueueStoreFailure(
        StepSyncQueueStoreFailureKind.corruptStorage,
      );
    }
    final String envelopeOwner;
    try {
      envelopeOwner = _canonicalOwner(envelopeOwnerRaw);
    } on DailyStepsValidationException {
      return const StepSyncQueueStoreFailure(
        StepSyncQueueStoreFailureKind.corruptStorage,
      );
    }
    if (envelopeOwner != canonicalOwner) {
      return const StepSyncQueueStoreFailure(
        StepSyncQueueStoreFailureKind.corruptStorage,
      );
    }

    final rawBatches = decoded['batches'];
    if (rawBatches is! List<Object?>) {
      return const StepSyncQueueStoreFailure(
        StepSyncQueueStoreFailureKind.corruptStorage,
      );
    }

    final byDate = <DateTime, PendingStepSyncBatch>{};
    for (final rawEntry in rawBatches) {
      switch (_classifyRawBatchEntry(
        rawEntry,
        canonicalOwner: canonicalOwner,
      )) {
        case _ExpectedOwnerBatchEntry(:final batch):
          final existing = byDate[batch.calendarDate];
          if (existing == null) {
            byDate[batch.calendarDate] = batch;
          } else {
            try {
              byDate[batch.calendarDate] = existing.coalesceWith(batch);
            } on DailyStepsValidationException {
              return const StepSyncQueueStoreFailure(
                StepSyncQueueStoreFailureKind.corruptStorage,
              );
            }
          }
        case _ForeignOwnerBatchEntry():
          // Foreign-owner entries inside this owner's envelope indicate
          // cross-owner storage contamination. Fail closed so foreign data is
          // never exposed, synchronized, or overwritten by this owner.
          return const StepSyncQueueStoreFailure(
            StepSyncQueueStoreFailureKind.corruptStorage,
          );
        case _MalformedBatchEntry():
          return const StepSyncQueueStoreFailure(
            StepSyncQueueStoreFailureKind.corruptStorage,
          );
      }
    }

    final sorted = byDate.values.toList(growable: false)
      ..sort((a, b) => a.calendarDate.compareTo(b.calendarDate));
    return StepSyncQueueStoreSuccess(
      List<PendingStepSyncBatch>.unmodifiable(sorted),
    );
  }

  _RawBatchEntryClassification _classifyRawBatchEntry(
    Object? rawEntry, {
    required String canonicalOwner,
  }) {
    if (rawEntry is! Map<Object?, Object?>) {
      return const _MalformedBatchEntry();
    }
    final map = <String, dynamic>{};
    for (final entry in rawEntry.entries) {
      final key = entry.key;
      if (key is! String) {
        return const _MalformedBatchEntry();
      }
      map[key] = entry.value;
    }

    try {
      final batch = PendingStepSyncBatch.fromJson(map);
      if (batch.ownerUserId == canonicalOwner) {
        return _ExpectedOwnerBatchEntry(batch);
      }
      return const _ForeignOwnerBatchEntry();
    } on DailyStepsValidationException {
      return const _MalformedBatchEntry();
    }
  }

  Future<StepSyncQueueStoreResult<List<PendingStepSyncBatch>>> _writeUnlocked({
    required String canonicalOwner,
    required String key,
    required List<PendingStepSyncBatch> batches,
  }) async {
    final byDate = <DateTime, PendingStepSyncBatch>{};
    for (final batch in batches) {
      if (batch.ownerUserId != canonicalOwner) {
        return const StepSyncQueueStoreFailure(
          StepSyncQueueStoreFailureKind.invalidOwner,
        );
      }
      final existing = byDate[batch.calendarDate];
      if (existing == null) {
        byDate[batch.calendarDate] = batch;
      } else {
        try {
          byDate[batch.calendarDate] = existing.coalesceWith(batch);
        } on DailyStepsValidationException {
          return const StepSyncQueueStoreFailure(
            StepSyncQueueStoreFailureKind.invalidData,
          );
        }
      }
    }

    if (byDate.length > _maxPendingBatches) {
      return const StepSyncQueueStoreFailure(
        StepSyncQueueStoreFailureKind.capacityExceeded,
      );
    }

    final sorted = byDate.values.toList(growable: false)
      ..sort((a, b) => a.calendarDate.compareTo(b.calendarDate));

    final String encoded;
    try {
      encoded = jsonEncode(<String, Object?>{
        'schema_version': currentEnvelopeSchemaVersion,
        'owner_user_id': canonicalOwner,
        'batches': [for (final batch in sorted) batch.toJson()],
      });
    } on Object {
      return const StepSyncQueueStoreFailure(
        StepSyncQueueStoreFailureKind.invalidData,
      );
    }

    try {
      final persisted = await _store.writeString(key, encoded);
      if (!persisted) {
        return const StepSyncQueueStoreFailure(
          StepSyncQueueStoreFailureKind.storageUnavailable,
        );
      }
      return StepSyncQueueStoreSuccess(
        List<PendingStepSyncBatch>.unmodifiable(sorted),
      );
    } on Object {
      return const StepSyncQueueStoreFailure(
        StepSyncQueueStoreFailureKind.storageUnavailable,
      );
    }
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

sealed class _RawBatchEntryClassification {
  const _RawBatchEntryClassification();
}

final class _ExpectedOwnerBatchEntry extends _RawBatchEntryClassification {
  const _ExpectedOwnerBatchEntry(this.batch);

  final PendingStepSyncBatch batch;
}

final class _ForeignOwnerBatchEntry extends _RawBatchEntryClassification {
  const _ForeignOwnerBatchEntry();
}

final class _MalformedBatchEntry extends _RawBatchEntryClassification {
  const _MalformedBatchEntry();
}
