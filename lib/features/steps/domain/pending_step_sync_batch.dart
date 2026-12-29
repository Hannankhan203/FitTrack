import 'daily_step_checkpoint.dart';
import 'daily_step_record.dart';
import 'daily_steps_repository.dart';
import 'daily_steps_values.dart';

/// Durable pending synchronization batch representing one authenticated
/// account's coalesced device-generated daily step target.
///
/// Only durable synchronization state and retry metadata are stored here.
/// Transient in-flight execution state stays strictly in memory inside
/// `AutomaticStepSyncCoordinator`, and authentication tokens or sensitive
/// session values are never stored in this model.
final class PendingStepSyncBatch {
  PendingStepSyncBatch({
    this.schemaVersion = currentSchemaVersion,
    required String batchId,
    required String ownerUserId,
    required DateTime calendarDate,
    required this.targetStepCount,
    this.lastSyncedSteps,
    String? lastSyncedRecordId,
    DateTime? lastSyncedUpdatedAt,
    this.isManualBaseline = false,
    DateTime? manualBaselineUpdatedAt,
    this.attemptCount = 0,
    required DateTime firstQueuedAt,
    required DateTime lastUpdatedAt,
    DateTime? lastAttemptAt,
    DateTime? nextRetryAt,
    this.lastFailureKind,
  }) : batchId = _validateBatchId(batchId),
       ownerUserId = stepsUuid(
         ownerUserId.trim(),
         'owner_user_id',
       ).toLowerCase(),
       calendarDate = stepsCalendarDate(calendarDate),
       lastSyncedRecordId = lastSyncedRecordId == null
           ? null
           : stepsUuid(
               lastSyncedRecordId.trim(),
               'last_synced_record_id',
             ).toLowerCase(),
       lastSyncedUpdatedAt = _validateOptionalTimestamp(
         lastSyncedUpdatedAt,
         'last_synced_updated_at',
       ),
       manualBaselineUpdatedAt = _validateOptionalTimestamp(
         manualBaselineUpdatedAt,
         'manual_baseline_updated_at',
       ),
       firstQueuedAt = _validateTimestamp(firstQueuedAt, 'first_queued_at'),
       lastUpdatedAt = _validateTimestamp(lastUpdatedAt, 'last_updated_at'),
       lastAttemptAt = _validateOptionalTimestamp(
         lastAttemptAt,
         'last_attempt_at',
       ),
       nextRetryAt = _validateOptionalTimestamp(nextRetryAt, 'next_retry_at') {
    if (schemaVersion != currentSchemaVersion) {
      throw const DailyStepsValidationException('schema_version');
    }
    stepsNonNegativeCount(targetStepCount, 'target_step_count');
    stepsNonNegativeCount(attemptCount, 'attempt_count');
    if (lastSyncedSteps != null) {
      stepsNonNegativeCount(lastSyncedSteps!, 'last_synced_steps');
    }
    if ((this.lastSyncedRecordId != null) !=
        (this.lastSyncedUpdatedAt != null)) {
      throw const DailyStepsValidationException('last_synced_updated_at');
    }
    if ((this.lastSyncedRecordId != null || this.lastSyncedUpdatedAt != null) &&
        lastSyncedSteps == null) {
      throw const DailyStepsValidationException('last_synced_steps');
    }
    if (this.lastUpdatedAt.isBefore(this.firstQueuedAt)) {
      throw const DailyStepsValidationException('last_updated_at');
    }
  }

  /// Persisted JSON schema version for forward-safe deserialization.
  static const int currentSchemaVersion = 1;

  static const int _minValidYear = 1970;
  static const int _maxValidYear = 9999;
  static const int _maxBatchIdLength = 128;
  static final RegExp _controlChars = RegExp(r'[\x00-\x1F\x7F]');
  static final RegExp _revisionSuffix = RegExp(r':r(\d+)$');

  final int schemaVersion;
  final String batchId;

  /// Canonical lowercase owner UUID.
  final String ownerUserId;

  /// Date-only UTC carrier retaining local calendar components (`yyyy-MM-dd`).
  final DateTime calendarDate;
  final int targetStepCount;
  final int? lastSyncedSteps;
  final String? lastSyncedRecordId;
  final DateTime? lastSyncedUpdatedAt;
  final bool isManualBaseline;
  final DateTime? manualBaselineUpdatedAt;
  final int attemptCount;
  final DateTime firstQueuedAt;
  final DateTime lastUpdatedAt;
  final DateTime? lastAttemptAt;
  final DateTime? nextRetryAt;
  final DailyStepsFailureKind? lastFailureKind;

  /// Builds a deterministic, revisioned batch identity for `(owner, date)`.
  static String buildBatchId({
    required String ownerUserId,
    required DateTime calendarDate,
    int revision = 1,
  }) {
    final canonicalOwner = stepsUuid(
      ownerUserId.trim(),
      'owner_user_id',
    ).toLowerCase();
    final dateText = formatStepsDate(calendarDate);
    if (revision < 1 || revision > maxStepCount) {
      throw const DailyStepsValidationException('batch_id');
    }
    return '$canonicalOwner:$dateText:r$revision';
  }

  /// Creates an initial pending synchronization batch from an active
  /// [DailyStepCheckpoint].
  factory PendingStepSyncBatch.fromCheckpoint(
    DailyStepCheckpoint checkpoint, {
    required DateTime queuedAt,
    int revision = 1,
  }) {
    final utcNow = queuedAt.toUtc();
    return PendingStepSyncBatch(
      batchId: buildBatchId(
        ownerUserId: checkpoint.ownerUserId,
        calendarDate: checkpoint.calendarDate,
        revision: revision,
      ),
      ownerUserId: checkpoint.ownerUserId,
      calendarDate: checkpoint.calendarDate,
      targetStepCount: checkpoint.accumulatedSteps,
      lastSyncedSteps: checkpoint.lastSyncedSteps,
      lastSyncedRecordId: checkpoint.lastSyncedRecordId,
      lastSyncedUpdatedAt: checkpoint.lastSyncedUpdatedAt,
      isManualBaseline: checkpoint.isManualBaseline,
      manualBaselineUpdatedAt: checkpoint.manualBaselineUpdatedAt,
      attemptCount: 0,
      firstQueuedAt: utcNow,
      lastUpdatedAt: utcNow,
    );
  }

  /// Coalesces an incoming target for the same `(ownerUserId, calendarDate)`.
  ///
  /// - Never lowers [targetStepCount] (preserves newer/higher counts).
  /// - Preserves [batchId] unchanged if the target did not materially increase.
  /// - Increments the [batchId] revision and clears stale retry failure state
  ///   when [targetStepCount] increases.
  PendingStepSyncBatch coalesceWith(PendingStepSyncBatch incoming) {
    if (incoming.ownerUserId != ownerUserId) {
      throw const DailyStepsValidationException('owner_user_id');
    }
    if (incoming.calendarDate != calendarDate) {
      throw const DailyStepsValidationException('record_date');
    }

    final targetIncreased = incoming.targetStepCount > targetStepCount;
    final nextTarget = targetIncreased
        ? incoming.targetStepCount
        : targetStepCount;
    final nextBatchId = targetIncreased
        ? _nextRevisionBatchId(batchId, ownerUserId, calendarDate)
        : batchId;

    final earliestQueued = incoming.firstQueuedAt.isBefore(firstQueuedAt)
        ? incoming.firstQueuedAt
        : firstQueuedAt;
    final latestUpdated = incoming.lastUpdatedAt.isAfter(lastUpdatedAt)
        ? incoming.lastUpdatedAt
        : lastUpdatedAt;
    final effectiveUpdated = latestUpdated.isBefore(earliestQueued)
        ? earliestQueued
        : latestUpdated;

    final useIncomingBaseline = _isBaselineNewer(
      candidateSteps: incoming.lastSyncedSteps,
      candidateUpdatedAt: incoming.lastSyncedUpdatedAt,
      currentSteps: lastSyncedSteps,
      currentUpdatedAt: lastSyncedUpdatedAt,
    );
    final nextSyncedSteps = useIncomingBaseline
        ? incoming.lastSyncedSteps
        : lastSyncedSteps;
    final nextSyncedRecordId = useIncomingBaseline
        ? incoming.lastSyncedRecordId
        : lastSyncedRecordId;
    final nextSyncedUpdatedAt = useIncomingBaseline
        ? incoming.lastSyncedUpdatedAt
        : lastSyncedUpdatedAt;

    final nextManualBaselineUpdatedAt = _latestOptionalTimestamp(
      manualBaselineUpdatedAt,
      incoming.manualBaselineUpdatedAt,
    );
    final nextIsManualBaseline = targetIncreased
        ? incoming.isManualBaseline
        : (isManualBaseline || incoming.isManualBaseline);

    return PendingStepSyncBatch(
      batchId: nextBatchId,
      ownerUserId: ownerUserId,
      calendarDate: calendarDate,
      targetStepCount: nextTarget,
      lastSyncedSteps: nextSyncedSteps,
      lastSyncedRecordId: nextSyncedRecordId,
      lastSyncedUpdatedAt: nextSyncedUpdatedAt,
      isManualBaseline: nextIsManualBaseline,
      manualBaselineUpdatedAt: nextManualBaselineUpdatedAt,
      attemptCount: targetIncreased ? 0 : attemptCount,
      firstQueuedAt: earliestQueued,
      lastUpdatedAt: effectiveUpdated,
      lastAttemptAt: lastAttemptAt,
      nextRetryAt: targetIncreased ? null : nextRetryAt,
      lastFailureKind: targetIncreased ? null : lastFailureKind,
    );
  }

  /// Records a server-confirmed remote baseline while preserving a newer
  /// [targetStepCount] and [batchId] (used when target grew while an older
  /// synchronization upload was in flight).
  PendingStepSyncBatch withConfirmedBaseline({
    required DailyStepRecord record,
    required DateTime updatedAt,
    bool preserveManualFlag = false,
  }) {
    if (record.ownerUserId.toLowerCase() != ownerUserId) {
      throw const DailyStepsValidationException('owner_user_id');
    }
    if (record.calendarDate != calendarDate) {
      throw const DailyStepsValidationException('record_date');
    }
    final utcUpdated = updatedAt.toUtc();
    final effectiveUpdated = utcUpdated.isBefore(firstQueuedAt)
        ? firstQueuedAt
        : utcUpdated;
    return PendingStepSyncBatch(
      batchId: batchId,
      ownerUserId: ownerUserId,
      calendarDate: calendarDate,
      targetStepCount: targetStepCount,
      lastSyncedSteps: record.stepCount,
      lastSyncedRecordId: record.id,
      lastSyncedUpdatedAt: record.updatedAt,
      isManualBaseline: preserveManualFlag ? isManualBaseline : false,
      manualBaselineUpdatedAt: manualBaselineUpdatedAt,
      attemptCount: 0,
      firstQueuedAt: firstQueuedAt,
      lastUpdatedAt: effectiveUpdated,
      lastAttemptAt: effectiveUpdated,
      nextRetryAt: null,
      lastFailureKind: null,
    );
  }

  /// Clears a stale remote baseline after remote deletion while keeping a newer
  /// in-flight target pending so the next pass inserts cleanly.
  PendingStepSyncBatch withClearedBaseline({required DateTime updatedAt}) {
    final utcUpdated = updatedAt.toUtc();
    final effectiveUpdated = utcUpdated.isBefore(firstQueuedAt)
        ? firstQueuedAt
        : utcUpdated;
    return PendingStepSyncBatch(
      batchId: batchId,
      ownerUserId: ownerUserId,
      calendarDate: calendarDate,
      targetStepCount: targetStepCount,
      lastSyncedSteps: null,
      lastSyncedRecordId: null,
      lastSyncedUpdatedAt: null,
      isManualBaseline: false,
      manualBaselineUpdatedAt: manualBaselineUpdatedAt,
      attemptCount: 0,
      firstQueuedAt: firstQueuedAt,
      lastUpdatedAt: effectiveUpdated,
      lastAttemptAt: effectiveUpdated,
      nextRetryAt: null,
      lastFailureKind: null,
    );
  }

  /// Records durable retry metadata after a failed synchronization attempt
  /// without changing [batchId] or [targetStepCount].
  PendingStepSyncBatch recordAttemptFailure({
    required DailyStepsFailureKind failureKind,
    required DateTime attemptedAt,
    DateTime? nextRetryAt,
  }) {
    final utcAttempt = attemptedAt.toUtc();
    final effectiveUpdated = utcAttempt.isBefore(lastUpdatedAt)
        ? lastUpdatedAt
        : utcAttempt;
    return PendingStepSyncBatch(
      batchId: batchId,
      ownerUserId: ownerUserId,
      calendarDate: calendarDate,
      targetStepCount: targetStepCount,
      lastSyncedSteps: lastSyncedSteps,
      lastSyncedRecordId: lastSyncedRecordId,
      lastSyncedUpdatedAt: lastSyncedUpdatedAt,
      isManualBaseline: isManualBaseline,
      manualBaselineUpdatedAt: manualBaselineUpdatedAt,
      attemptCount: attemptCount < maxStepCount
          ? attemptCount + 1
          : maxStepCount,
      firstQueuedAt: firstQueuedAt,
      lastUpdatedAt: effectiveUpdated.isBefore(firstQueuedAt)
          ? firstQueuedAt
          : effectiveUpdated,
      lastAttemptAt: utcAttempt,
      nextRetryAt: nextRetryAt?.toUtc(),
      lastFailureKind: failureKind,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'schema_version': schemaVersion,
    'batch_id': batchId,
    'owner_user_id': ownerUserId,
    'calendar_date': formatStepsDate(calendarDate),
    'target_step_count': targetStepCount,
    'last_synced_steps': lastSyncedSteps,
    'last_synced_record_id': lastSyncedRecordId,
    'last_synced_updated_at': lastSyncedUpdatedAt?.toIso8601String(),
    'is_manual_baseline': isManualBaseline,
    'manual_baseline_updated_at': manualBaselineUpdatedAt?.toIso8601String(),
    'attempt_count': attemptCount,
    'first_queued_at': firstQueuedAt.toIso8601String(),
    'last_updated_at': lastUpdatedAt.toIso8601String(),
    'last_attempt_at': lastAttemptAt?.toIso8601String(),
    'next_retry_at': nextRetryAt?.toIso8601String(),
    'last_failure_kind': lastFailureKind == null
        ? null
        : _failureKindToId(lastFailureKind!),
  };

  /// Strictly deserializes a batch map, throwing
  /// [DailyStepsValidationException] on malformed, outdated, or invalid data.
  factory PendingStepSyncBatch.fromJson(Map<String, dynamic> json) {
    final version = json['schema_version'];
    if (version is! int || version != currentSchemaVersion) {
      throw const DailyStepsValidationException('schema_version');
    }
    final isManualBaseline = json['is_manual_baseline'];
    if (isManualBaseline is! bool) {
      throw const DailyStepsValidationException('is_manual_baseline');
    }
    final rawFailureKind = json['last_failure_kind'];
    final DailyStepsFailureKind? failureKind;
    if (rawFailureKind == null) {
      failureKind = null;
    } else if (rawFailureKind is String) {
      failureKind = _failureKindFromId(rawFailureKind);
      if (failureKind == null) {
        throw const DailyStepsValidationException('last_failure_kind');
      }
    } else {
      throw const DailyStepsValidationException('last_failure_kind');
    }

    return PendingStepSyncBatch(
      schemaVersion: version,
      batchId: stepsRequiredString(json, 'batch_id'),
      ownerUserId: stepsRequiredString(json, 'owner_user_id'),
      calendarDate: parseStepsDate(json['calendar_date']),
      targetStepCount: stepsRequiredInt(json, 'target_step_count'),
      lastSyncedSteps: _optionalInt(json, 'last_synced_steps'),
      lastSyncedRecordId: _optionalString(json, 'last_synced_record_id'),
      lastSyncedUpdatedAt: _optionalTimestamp(json, 'last_synced_updated_at'),
      isManualBaseline: isManualBaseline,
      manualBaselineUpdatedAt: _optionalTimestamp(
        json,
        'manual_baseline_updated_at',
      ),
      attemptCount: stepsRequiredInt(json, 'attempt_count'),
      firstQueuedAt: stepsRequiredTimestamp(json, 'first_queued_at'),
      lastUpdatedAt: stepsRequiredTimestamp(json, 'last_updated_at'),
      lastAttemptAt: _optionalTimestamp(json, 'last_attempt_at'),
      nextRetryAt: _optionalTimestamp(json, 'next_retry_at'),
      lastFailureKind: failureKind,
    );
  }

  /// Safely decodes a persisted batch and verifies that its owner matches
  /// [expectedOwnerUserId]. Returns `null` on malformed, unsupported, or
  /// foreign-owner payloads without throwing.
  static PendingStepSyncBatch? tryFromJson(
    Object? raw, {
    required String expectedOwnerUserId,
  }) {
    if (raw is! Map<Object?, Object?>) return null;
    final String normalizedExpected;
    try {
      normalizedExpected = stepsUuid(
        expectedOwnerUserId.trim(),
        'owner_user_id',
      ).toLowerCase();
    } on DailyStepsValidationException {
      return null;
    }

    final map = <String, dynamic>{};
    for (final entry in raw.entries) {
      final key = entry.key;
      if (key is! String) return null;
      map[key] = entry.value;
    }

    try {
      final batch = PendingStepSyncBatch.fromJson(map);
      if (batch.ownerUserId != normalizedExpected) {
        return null;
      }
      return batch;
    } on DailyStepsValidationException {
      return null;
    }
  }

  static String _validateBatchId(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty ||
        trimmed.length > _maxBatchIdLength ||
        _controlChars.hasMatch(trimmed)) {
      throw const DailyStepsValidationException('batch_id');
    }
    return trimmed;
  }

  static DateTime _validateTimestamp(DateTime value, String field) {
    final utc = value.toUtc();
    if (utc.year < _minValidYear || utc.year > _maxValidYear) {
      throw DailyStepsValidationException(field);
    }
    return utc;
  }

  static DateTime? _validateOptionalTimestamp(DateTime? value, String field) =>
      value == null ? null : _validateTimestamp(value, field);

  static String _nextRevisionBatchId(
    String currentBatchId,
    String ownerUserId,
    DateTime calendarDate,
  ) {
    final match = _revisionSuffix.firstMatch(currentBatchId);
    if (match != null) {
      final currentRev = int.tryParse(match.group(1)!);
      if (currentRev != null && currentRev >= 1 && currentRev < maxStepCount) {
        return buildBatchId(
          ownerUserId: ownerUserId,
          calendarDate: calendarDate,
          revision: currentRev + 1,
        );
      }
    }
    return buildBatchId(
      ownerUserId: ownerUserId,
      calendarDate: calendarDate,
      revision: 2,
    );
  }

  static bool _isBaselineNewer({
    required int? candidateSteps,
    required DateTime? candidateUpdatedAt,
    required int? currentSteps,
    required DateTime? currentUpdatedAt,
  }) {
    if (candidateUpdatedAt != null && currentUpdatedAt != null) {
      return candidateUpdatedAt.isAfter(currentUpdatedAt);
    }
    if (candidateUpdatedAt != null && currentUpdatedAt == null) {
      return true;
    }
    if (candidateUpdatedAt == null && currentUpdatedAt != null) {
      return false;
    }
    if (candidateSteps != null && currentSteps == null) {
      return true;
    }
    if (candidateSteps != null && currentSteps != null) {
      return candidateSteps > currentSteps;
    }
    return false;
  }

  static DateTime? _latestOptionalTimestamp(DateTime? a, DateTime? b) {
    if (a == null) return b;
    if (b == null) return a;
    return b.isAfter(a) ? b : a;
  }

  static String _failureKindToId(DailyStepsFailureKind kind) => switch (kind) {
    DailyStepsFailureKind.unauthenticated => 'unauthenticated',
    DailyStepsFailureKind.permissionDenied => 'permission_denied',
    DailyStepsFailureKind.ownershipMismatch => 'ownership_mismatch',
    DailyStepsFailureKind.notFound => 'not_found',
    DailyStepsFailureKind.invalidData => 'invalid_data',
    DailyStepsFailureKind.conflict => 'conflict',
    DailyStepsFailureKind.unavailable => 'unavailable',
    DailyStepsFailureKind.unexpected => 'unexpected',
  };

  static DailyStepsFailureKind? _failureKindFromId(String id) => switch (id) {
    'unauthenticated' => DailyStepsFailureKind.unauthenticated,
    'permission_denied' => DailyStepsFailureKind.permissionDenied,
    'ownership_mismatch' => DailyStepsFailureKind.ownershipMismatch,
    'not_found' => DailyStepsFailureKind.notFound,
    'invalid_data' => DailyStepsFailureKind.invalidData,
    'conflict' => DailyStepsFailureKind.conflict,
    'unavailable' => DailyStepsFailureKind.unavailable,
    'unexpected' => DailyStepsFailureKind.unexpected,
    _ => null,
  };

  static int? _optionalInt(Map<String, dynamic> json, String field) {
    final value = json[field];
    if (value == null) return null;
    if (value is! int) throw DailyStepsValidationException(field);
    return value;
  }

  static String? _optionalString(Map<String, dynamic> json, String field) {
    final value = json[field];
    if (value == null) return null;
    if (value is! String || value.trim().isEmpty) {
      throw DailyStepsValidationException(field);
    }
    return value;
  }

  static DateTime? _optionalTimestamp(Map<String, dynamic> json, String field) {
    final value = json[field];
    if (value == null) return null;
    if (value is! String) throw DailyStepsValidationException(field);
    try {
      return DateTime.parse(value).toUtc();
    } on FormatException {
      throw DailyStepsValidationException(field);
    }
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PendingStepSyncBatch &&
          other.schemaVersion == schemaVersion &&
          other.batchId == batchId &&
          other.ownerUserId == ownerUserId &&
          other.calendarDate == calendarDate &&
          other.targetStepCount == targetStepCount &&
          other.lastSyncedSteps == lastSyncedSteps &&
          other.lastSyncedRecordId == lastSyncedRecordId &&
          other.lastSyncedUpdatedAt == lastSyncedUpdatedAt &&
          other.isManualBaseline == isManualBaseline &&
          other.manualBaselineUpdatedAt == manualBaselineUpdatedAt &&
          other.attemptCount == attemptCount &&
          other.firstQueuedAt == firstQueuedAt &&
          other.lastUpdatedAt == lastUpdatedAt &&
          other.lastAttemptAt == lastAttemptAt &&
          other.nextRetryAt == nextRetryAt &&
          other.lastFailureKind == lastFailureKind;

  @override
  int get hashCode => Object.hash(
    schemaVersion,
    batchId,
    ownerUserId,
    calendarDate,
    targetStepCount,
    lastSyncedSteps,
    lastSyncedRecordId,
    lastSyncedUpdatedAt,
    isManualBaseline,
    manualBaselineUpdatedAt,
    attemptCount,
    firstQueuedAt,
    lastUpdatedAt,
    lastAttemptAt,
    nextRetryAt,
    lastFailureKind,
  );
}
