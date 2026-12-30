import 'daily_step_record.dart';
import 'daily_steps_values.dart';
import 'step_goal.dart';
import 'step_goal_history_entry.dart';

abstract interface class DailyStepsRepository {
  Future<DailyStepsResult<DailyStepRecord?>> getForDate(DateTime calendarDate);

  /// Inclusive calendar-date bounds, newest first, with an exclusive cursor.
  Future<DailyStepsResult<List<DailyStepRecord>>> list({
    required DateTime from,
    required DateTime through,
    DateTime? beforeDate,
    int limit = 30,
  });

  Future<DailyStepsResult<DailyStepRecord>> create(DailyStepRecordDraft draft);
  Future<DailyStepsResult<DailyStepRecord>> update(
    String id,
    DailyStepRecordDraft draft, {
    DateTime? expectedUpdatedAt,
  });

  /// Creates when the date is empty. If a row exists, [updateRecordId] must
  /// match it; omitted/mismatched identity returns conflict without replacing
  /// the saved count.
  Future<DailyStepsResult<DailyStepRecord>> saveForDate(
    DailyStepRecordDraft draft, {
    String? updateRecordId,
    DateTime? expectedUpdatedAt,
  });

  Future<DailyStepsResult<void>> delete(
    String id, {
    DateTime? expectedUpdatedAt,
  });
  Future<DailyStepsResult<StepGoal?>> getGoal();
  Future<DailyStepsResult<StepGoal>> saveGoal(StepGoalDraft draft);
}

/// Optional extension for repositories supporting effective-dated daily step
/// goal history (`public.daily_step_goal_history`).
abstract interface class StepGoalHistoryRepository
    implements DailyStepsRepository {
  /// Returns effective-dated goals sorted ascending by `effectiveDate`,
  /// optionally filtered to `effectiveDate <= through`.
  Future<DailyStepsResult<List<StepGoalHistoryEntry>>> listGoalHistory({
    DateTime? through,
  });

  /// Upserts one effective-dated goal for `(ownerUserId, draft.effectiveDate)`
  /// so retries never create duplicate history entries.
  Future<DailyStepsResult<StepGoalHistoryEntry>> saveGoalHistory(
    StepGoalHistoryDraft draft,
  );
}

sealed class DailyStepsResult<T> {
  const DailyStepsResult();
}

final class DailyStepsSuccess<T> extends DailyStepsResult<T> {
  const DailyStepsSuccess(this.value);
  final T value;
}

final class DailyStepsFailure<T> extends DailyStepsResult<T> {
  const DailyStepsFailure(this.kind);
  final DailyStepsFailureKind kind;
}

enum DailyStepsFailureKind {
  unauthenticated,
  permissionDenied,
  ownershipMismatch,
  notFound,
  invalidData,
  conflict,
  unavailable,
  unexpected,
}

/// Exposed for consistency in date-range validation without coupling widgets
/// to persistence details.
DateTime normalizedStepsDate(DateTime value) => stepsCalendarDate(value);
