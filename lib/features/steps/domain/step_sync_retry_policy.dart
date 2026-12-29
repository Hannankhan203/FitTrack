import 'package:flutter/foundation.dart';

import 'daily_steps_repository.dart';
import 'daily_steps_values.dart';
import 'pending_step_sync_batch.dart';

/// High-level retry and recovery classification for failed pending step
/// synchronization batches.
enum StepSyncFailureClass {
  /// Recoverable connectivity, timeout, or transient service failure eligible
  /// for bounded exponential backoff.
  transient,

  /// Authentication session expiry or missing credentials; waits for
  /// authenticated session restoration rather than spinning on a retry timer.
  authentication,

  /// Permission denial or ownership mismatch; preserved without repeated
  /// retries until an explicit account or permission reconciliation event.
  permissionOrOwnership,

  /// Authoritative remote conflict (such as a `health_integration` record);
  /// preserves Prompt 2 conflict semantics without blocking eligible later
  /// dates or spinning in a retry loop.
  authoritativeConflict,

  /// Permanent invalid payload or domain constraint error; preserved safely
  /// for diagnosis and explicit recovery without deletion or retry loops.
  permanentInvalidData,
}

/// Diagnosable non-transient blocked state for a pending synchronization batch.
@immutable
final class StepSyncBlockedState {
  StepSyncBlockedState({
    required this.failureClass,
    required this.failureKind,
    required DateTime calendarDate,
    required this.attemptCount,
    DateTime? lastAttemptAt,
  }) : calendarDate = stepsCalendarDate(calendarDate),
       lastAttemptAt = lastAttemptAt?.toUtc();

  final StepSyncFailureClass failureClass;
  final DailyStepsFailureKind failureKind;

  /// Date-only UTC carrier (`yyyy-MM-dd`) for the blocked batch.
  final DateTime calendarDate;
  final int attemptCount;
  final DateTime? lastAttemptAt;

  bool get requiresAuthRestoration =>
      failureClass == StepSyncFailureClass.authentication;

  bool get requiresPermissionReconciliation =>
      failureClass == StepSyncFailureClass.permissionOrOwnership;

  bool get requiresDataRecovery =>
      failureClass == StepSyncFailureClass.permanentInvalidData;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is StepSyncBlockedState &&
          other.failureClass == failureClass &&
          other.failureKind == failureKind &&
          other.calendarDate == calendarDate &&
          other.attemptCount == attemptCount &&
          other.lastAttemptAt == lastAttemptAt;

  @override
  int get hashCode => Object.hash(
    failureClass,
    failureKind,
    calendarDate,
    attemptCount,
    lastAttemptAt,
  );

  @override
  String toString() =>
      'StepSyncBlockedState('
      'class: $failureClass, '
      'kind: $failureKind, '
      'date: ${formatStepsDate(calendarDate)}, '
      'attempts: $attemptCount, '
      'lastAttemptAt: $lastAttemptAt)';
}

/// Deterministic bounded exponential backoff and failure-classification policy
/// for FitTrack's durable offline step synchronization queue.
///
/// Default transient retry progression:
/// - Attempt 1: 5 seconds
/// - Attempt 2: 15 seconds
/// - Attempt 3: 45 seconds
/// - Attempt 4: 2 minutes
/// - Attempt 5: 5 minutes
/// - Attempt 6+: 15 minutes maximum
@immutable
final class StepSyncRetryPolicy {
  const StepSyncRetryPolicy({
    this.backoffSchedule = defaultBackoffSchedule,
  });

  static const List<Duration> defaultBackoffSchedule = <Duration>[
    Duration(seconds: 5),
    Duration(seconds: 15),
    Duration(seconds: 45),
    Duration(minutes: 2),
    Duration(minutes: 5),
    Duration(minutes: 15),
  ];

  final List<Duration> backoffSchedule;

  /// Classifies a repository [DailyStepsFailureKind] into a durable retry
  /// handling category.
  static StepSyncFailureClass classifyFailure(DailyStepsFailureKind kind) =>
      switch (kind) {
        DailyStepsFailureKind.unavailable ||
        DailyStepsFailureKind.unexpected ||
        DailyStepsFailureKind.notFound => StepSyncFailureClass.transient,
        DailyStepsFailureKind.unauthenticated =>
          StepSyncFailureClass.authentication,
        DailyStepsFailureKind.permissionDenied ||
        DailyStepsFailureKind.ownershipMismatch =>
          StepSyncFailureClass.permissionOrOwnership,
        DailyStepsFailureKind.conflict =>
          StepSyncFailureClass.authoritativeConflict,
        DailyStepsFailureKind.invalidData =>
          StepSyncFailureClass.permanentInvalidData,
      };

  /// Returns the bounded exponential backoff delay for 1-based [attemptNumber].
  Duration delayForAttempt(int attemptNumber) {
    final schedule = backoffSchedule.isEmpty
        ? defaultBackoffSchedule
        : backoffSchedule;
    final clampedIndex = attemptNumber <= 1
        ? 0
        : (attemptNumber - 1 >= schedule.length
              ? schedule.length - 1
              : attemptNumber - 1);
    final delay = schedule[clampedIndex];
    return delay.isNegative ? Duration.zero : delay;
  }

  /// Computes the persisted UTC `nextRetryAt` timestamp for a failed attempt,
  /// or `null` when automatic backoff scheduling must not be used.
  DateTime? computeNextRetryAt({
    required DailyStepsFailureKind failureKind,
    required int nextAttemptCount,
    required DateTime attemptedAt,
  }) {
    if (classifyFailure(failureKind) != StepSyncFailureClass.transient) {
      return null;
    }
    return attemptedAt.toUtc().add(delayForAttempt(nextAttemptCount));
  }

  /// Returns `true` when [batch] has a future `nextRetryAt` relative to [now].
  bool isDeferredByBackoff(
    PendingStepSyncBatch batch, {
    required DateTime now,
  }) {
    final scheduled = batch.nextRetryAt;
    return scheduled != null && scheduled.isAfter(now.toUtc());
  }

  /// Returns `true` when [batch] represents a non-transient blocked state
  /// requiring auth restoration, permission reconciliation, or explicit data
  /// recovery rather than automatic backoff retries.
  static StepSyncBlockedState? blockedStateForBatch(
    PendingStepSyncBatch batch,
  ) {
    final kind = batch.lastFailureKind;
    if (kind == null) return null;
    final failureClass = classifyFailure(kind);
    return switch (failureClass) {
      StepSyncFailureClass.authentication ||
      StepSyncFailureClass.permissionOrOwnership ||
      StepSyncFailureClass.permanentInvalidData => StepSyncBlockedState(
        failureClass: failureClass,
        failureKind: kind,
        calendarDate: batch.calendarDate,
        attemptCount: batch.attemptCount,
        lastAttemptAt: batch.lastAttemptAt,
      ),
      StepSyncFailureClass.transient ||
      StepSyncFailureClass.authoritativeConflict => null,
    };
  }
}
