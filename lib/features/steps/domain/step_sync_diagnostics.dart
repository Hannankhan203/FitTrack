import 'package:flutter/foundation.dart';

import 'daily_steps_values.dart';

/// Clear, concise user-facing synchronization states for automatic step
/// tracking.
///
/// Always distinguishes local durability, active uploading, true offline
/// availability, backoff wait while online, and states requiring user or
/// session action without exposing raw technical details.
enum StepSyncDisplayStatus {
  /// No unsynchronized checkpoint or durable queued batches remain, and no
  /// storage or conflict blockers are active.
  synced,

  /// Local steps are durably saved on-device and queued to sync once debounce
  /// thresholds or normal sync triggers run.
  pending,

  /// A remote synchronization pass is actively uploading pending batches.
  syncing,

  /// Pending local steps are waiting because the device currently reports no
  /// usable network connection.
  offline,

  /// Pending local steps experienced a transient sync error while online (or
  /// network status is unknown) and an automatic retry is scheduled.
  retryScheduled,

  /// Synchronization needs attention (authentication restoration, permission
  /// or account reconciliation, authoritative conflict, or local storage/queue
  /// protection issue).
  actionRequired,
}

/// High-level, non-technical reason why [StepSyncDisplayStatus.actionRequired]
/// is active.
enum StepSyncActionReason {
  authentication,
  permissionOrOwnership,
  authoritativeConflict,
  storageIssue,
  invalidData,
  rolloverBlocked,
}

/// Bounded internal diagnostic categories covering every offline tracking and
/// synchronization failure or scheduling state.
enum StepSyncDiagnosticCategory {
  nativeSpoolPersistenceFailure,
  pendingQueueCorruption,
  pendingQueueCapacityExhausted,
  localCheckpointPersistenceFailure,
  remoteSyncFailure,
  authenticationPause,
  permissionOrOwnershipBlock,
  authoritativeRecordConflict,
  scheduledRetry,
}

/// One redacted, immutable diagnostic record captured for offline step
/// tracking and synchronization troubleshooting.
///
/// Never stores access tokens, auth headers, owner UUIDs, or cross-owner data.
@immutable
final class StepSyncDiagnosticEntry {
  StepSyncDiagnosticEntry({
    required this.category,
    required DateTime occurredAt,
    required String code,
    DateTime? calendarDate,
    this.attemptCount,
    DateTime? nextRetryAt,
  }) : occurredAt = occurredAt.toUtc(),
       code = redactStepSyncDiagnosticCode(code),
       calendarDate = calendarDate == null
           ? null
           : stepsCalendarDate(calendarDate),
       nextRetryAt = nextRetryAt?.toUtc();

  final StepSyncDiagnosticCategory category;
  final DateTime occurredAt;
  final String code;
  final DateTime? calendarDate;
  final int? attemptCount;
  final DateTime? nextRetryAt;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is StepSyncDiagnosticEntry &&
          other.category == category &&
          other.occurredAt == occurredAt &&
          other.code == code &&
          other.calendarDate == calendarDate &&
          other.attemptCount == attemptCount &&
          other.nextRetryAt == nextRetryAt;

  @override
  int get hashCode => Object.hash(
    category,
    occurredAt,
    code,
    calendarDate,
    attemptCount,
    nextRetryAt,
  );

  @override
  String toString() =>
      'StepSyncDiagnosticEntry('
      'category: ${category.name}, '
      'code: $code, '
      'occurredAt: $occurredAt'
      '${calendarDate == null ? '' : ', date: ${formatStepsDate(calendarDate!)}'}'
      '${attemptCount == null ? '' : ', attempts: $attemptCount'}'
      '${nextRetryAt == null ? '' : ', nextRetryAt: $nextRetryAt'})';
}

/// Redacts UUIDs, bearer/JWT-like tokens, email addresses, and control
/// characters from diagnostic codes and bounds length to prevent sensitive data
/// leakage.
String redactStepSyncDiagnosticCode(String raw) {
  var sanitized = raw.trim();
  if (sanitized.isEmpty) return 'unknown';
  sanitized = sanitized.replaceAll(_uuidPattern, '[redacted]');
  sanitized = sanitized.replaceAll(_jwtPattern, '[redacted]');
  sanitized = sanitized.replaceAll(_bearerPattern, 'Bearer [redacted]');
  sanitized = sanitized.replaceAll(_emailPattern, '[redacted]');
  sanitized = sanitized.replaceAll(_controlWhitespacePattern, ' ').trim();
  if (sanitized.isEmpty) return 'unknown';
  if (sanitized.length > _maxDiagnosticCodeLength) {
    return sanitized.substring(0, _maxDiagnosticCodeLength).trimRight();
  }
  return sanitized;
}

const int _maxDiagnosticCodeLength = 80;

final RegExp _uuidPattern = RegExp(
  r'[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}',
);
final RegExp _jwtPattern = RegExp(
  r'eyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}',
);
final RegExp _bearerPattern = RegExp(
  r'Bearer\s+[A-Za-z0-9._~+/=-]+',
  caseSensitive: false,
);
final RegExp _emailPattern = RegExp(
  r'[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}',
);
final RegExp _controlWhitespacePattern = RegExp(r'[\x00-\x1F\x7F\s]+');

/// Bounded, owner-scoped in-memory ring buffer for redacted step sync
/// diagnostics.
///
/// Must be cleared on owner detach, account switch, and controller/coordinator
/// disposal so diagnostic state never crosses account boundaries.
final class StepSyncDiagnosticsBuffer {
  StepSyncDiagnosticsBuffer({this.maxEntries = defaultMaxEntries}) {
    if (maxEntries < 1) {
      throw ArgumentError.value(maxEntries, 'maxEntries', 'Must be >= 1.');
    }
  }

  static const int defaultMaxEntries = 24;

  final int maxEntries;
  final List<StepSyncDiagnosticEntry> _entries = <StepSyncDiagnosticEntry>[];

  List<StepSyncDiagnosticEntry> get entries =>
      List<StepSyncDiagnosticEntry>.unmodifiable(_entries);

  bool get isEmpty => _entries.isEmpty;

  StepSyncDiagnosticEntry? get latest =>
      _entries.isEmpty ? null : _entries.last;

  void record({
    required StepSyncDiagnosticCategory category,
    required DateTime occurredAt,
    required String code,
    DateTime? calendarDate,
    int? attemptCount,
    DateTime? nextRetryAt,
  }) {
    final entry = StepSyncDiagnosticEntry(
      category: category,
      occurredAt: occurredAt,
      code: code,
      calendarDate: calendarDate,
      attemptCount: attemptCount,
      nextRetryAt: nextRetryAt,
    );
    if (_entries.length >= maxEntries) {
      _entries.removeAt(0);
    }
    _entries.add(entry);
  }

  StepSyncDiagnosticEntry? latestFor(StepSyncDiagnosticCategory category) {
    for (var i = _entries.length - 1; i >= 0; i--) {
      if (_entries[i].category == category) return _entries[i];
    }
    return null;
  }

  bool hasCategory(StepSyncDiagnosticCategory category) =>
      latestFor(category) != null;

  void clear() {
    _entries.clear();
  }
}
