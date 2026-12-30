import 'dart:async';

import 'package:fittrack/features/steps/domain/daily_step_record.dart';
import 'package:fittrack/features/steps/domain/daily_steps_repository.dart';
import 'package:fittrack/features/steps/domain/daily_steps_values.dart';
import 'package:fittrack/features/steps/domain/step_goal.dart';
import 'package:fittrack/features/steps/domain/step_goal_history_entry.dart';

const fakeStepsOwner = '123e4567-e89b-42d3-a456-426614174099';

class FakeDailyStepsRepository implements StepGoalHistoryRepository {
  FakeDailyStepsRepository({DateTime? now}) : now = now ?? DateTime.now();

  final DateTime now;
  final records = <String, DailyStepRecord>{};
  final goalHistory = <String, StepGoalHistoryEntry>{};
  StepGoal? goal;
  DailyStepsFailureKind? recordReadFailure;
  DailyStepsFailureKind? goalReadFailure;
  DailyStepsFailureKind? goalHistoryReadFailure;
  DailyStepsFailureKind? saveGoalHistoryFailure;
  DailyStepsFailureKind? saveRecordFailure;
  DailyStepsFailureKind? saveGoalFailure;
  DailyStepsFailureKind? listFailure;
  DailyStepsFailureKind? deleteFailure;
  Completer<void>? recordSaveGate;
  Completer<void>? goalSaveGate;
  Completer<void>? listGate;
  final listGatesByCall = <int, Completer<void>>{};
  int getForDateCalls = 0;
  int getGoalCalls = 0;
  int saveForDateCalls = 0;
  int saveGoalCalls = 0;
  int listCalls = 0;
  String? lastUpdatedId;
  DailyStepRecordDraft? lastRecordDraft;
  final requestedDates = <DateTime>[];
  final requestedCursors = <DateTime?>[];
  final requestedRanges = <(DateTime, DateTime)>[];
  final requestedLimits = <int>[];
  List<DailyStepRecord> Function(int call, DateTime? beforeDate)?
  listPageOverride;

  String _key(DateTime date) => formatStepsDate(date);

  DailyStepRecord _record(String id, DailyStepRecordDraft draft) =>
      DailyStepRecord(
        id: id,
        ownerUserId: fakeStepsOwner,
        calendarDate: draft.calendarDate,
        stepCount: draft.stepCount,
        source: draft.source,
        createdAt: records[id]?.createdAt ?? DateTime.utc(2026, 1, 1),
        updatedAt: DateTime.now().toUtc(),
      );

  @override
  Future<DailyStepsResult<DailyStepRecord?>> getForDate(
    DateTime calendarDate,
  ) async {
    getForDateCalls++;
    requestedDates.add(calendarDate);
    if (recordReadFailure case final kind?) return DailyStepsFailure(kind);
    final dateKey = _key(calendarDate);
    return DailyStepsSuccess(records[dateKey]);
  }

  @override
  Future<DailyStepsResult<List<DailyStepRecord>>> list({
    required DateTime from,
    required DateTime through,
    DateTime? beforeDate,
    int limit = 30,
  }) async {
    listCalls++;
    requestedCursors.add(beforeDate);
    requestedRanges.add((from, through));
    requestedLimits.add(limit);
    await listGatesByCall[listCalls]?.future;
    await listGate?.future;
    if (listFailure case final kind?) return DailyStepsFailure(kind);
    if (listPageOverride case final override?) {
      return DailyStepsSuccess(
        List.unmodifiable(override(listCalls, beforeDate)),
      );
    }
    final result =
        records.values
            .where(
              (record) =>
                  !record.calendarDate.isBefore(from) &&
                  !record.calendarDate.isAfter(through) &&
                  (beforeDate == null ||
                      record.calendarDate.isBefore(beforeDate)),
            )
            .toList()
          ..sort((a, b) => b.calendarDate.compareTo(a.calendarDate));
    return DailyStepsSuccess(List.unmodifiable(result.take(limit)));
  }

  @override
  Future<DailyStepsResult<DailyStepRecord>> create(
    DailyStepRecordDraft draft,
  ) => saveForDate(draft);

  @override
  Future<DailyStepsResult<DailyStepRecord>> update(
    String id,
    DailyStepRecordDraft draft, {
    DateTime? expectedUpdatedAt,
  }) => saveForDate(
    draft,
    updateRecordId: id,
    expectedUpdatedAt: expectedUpdatedAt,
  );

  @override
  Future<DailyStepsResult<DailyStepRecord>> saveForDate(
    DailyStepRecordDraft draft, {
    String? updateRecordId,
    DateTime? expectedUpdatedAt,
  }) async {
    saveForDateCalls++;
    lastUpdatedId = updateRecordId;
    lastRecordDraft = draft;
    await recordSaveGate?.future;
    if (saveRecordFailure case final kind?) return DailyStepsFailure(kind);
    final key = _key(draft.calendarDate);
    final existing = records[key];
    if (existing == null && updateRecordId != null) {
      return const DailyStepsFailure(DailyStepsFailureKind.notFound);
    }
    if (existing != null && existing.id != updateRecordId) {
      return const DailyStepsFailure(DailyStepsFailureKind.conflict);
    }
    if (existing != null &&
        expectedUpdatedAt != null &&
        !existing.updatedAt.isAtSameMomentAs(expectedUpdatedAt.toUtc())) {
      return const DailyStepsFailure(DailyStepsFailureKind.conflict);
    }
    final id = existing?.id ?? '123e4567-e89b-42d3-a456-426614174001';
    final record = _record(id, draft);
    records[key] = record;
    return DailyStepsSuccess(record);
  }

  @override
  Future<DailyStepsResult<void>> delete(
    String id, {
    DateTime? expectedUpdatedAt,
  }) async {
    if (deleteFailure case final kind?) return DailyStepsFailure(kind);
    final entry = records.entries
        .where((entry) => entry.value.id == id)
        .firstOrNull;
    if (entry == null) {
      return DailyStepsFailure(
        expectedUpdatedAt == null
            ? DailyStepsFailureKind.notFound
            : DailyStepsFailureKind.conflict,
      );
    }
    if (expectedUpdatedAt != null &&
        !entry.value.updatedAt.isAtSameMomentAs(expectedUpdatedAt.toUtc())) {
      return const DailyStepsFailure(DailyStepsFailureKind.conflict);
    }
    records.remove(entry.key);
    return const DailyStepsSuccess(null);
  }

  @override
  Future<DailyStepsResult<StepGoal?>> getGoal() async {
    getGoalCalls++;
    if (goalReadFailure case final kind?) return DailyStepsFailure(kind);
    return DailyStepsSuccess(goal);
  }

  @override
  Future<DailyStepsResult<StepGoal>> saveGoal(StepGoalDraft draft) async {
    saveGoalCalls++;
    await goalSaveGate?.future;
    if (saveGoalFailure case final kind?) return DailyStepsFailure(kind);
    goal = StepGoal(
      userId: fakeStepsOwner,
      dailyTarget: draft.dailyTarget,
      createdAt: goal?.createdAt ?? DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.now().toUtc(),
    );
    return DailyStepsSuccess(goal!);
  }

  @override
  Future<DailyStepsResult<List<StepGoalHistoryEntry>>> listGoalHistory({
    DateTime? through,
  }) async {
    if (goalHistoryReadFailure case final kind?) {
      return DailyStepsFailure(kind);
    }
    final normalizedThrough = through == null
        ? null
        : stepsCalendarDate(through);
    final entries =
        goalHistory.values
            .where(
              (entry) =>
                  normalizedThrough == null ||
                  !entry.effectiveDate.isAfter(normalizedThrough),
            )
            .toList()
          ..sort((a, b) => a.effectiveDate.compareTo(b.effectiveDate));
    return DailyStepsSuccess(List<StepGoalHistoryEntry>.unmodifiable(entries));
  }

  @override
  Future<DailyStepsResult<StepGoalHistoryEntry>> saveGoalHistory(
    StepGoalHistoryDraft draft,
  ) async {
    if (saveGoalHistoryFailure case final kind?) {
      return DailyStepsFailure(kind);
    }
    final key = _key(draft.effectiveDate);
    final existing = goalHistory[key];
    final suffix = (goalHistory.length + 1).toString().padLeft(3, '0');
    final entry = StepGoalHistoryEntry(
      id: existing?.id ?? '123e4567-e89b-42d3-a456-426614174$suffix',
      ownerUserId: fakeStepsOwner,
      effectiveDate: draft.effectiveDate,
      dailyTarget: draft.dailyTarget,
      createdAt: existing?.createdAt ?? DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.now().toUtc(),
    );
    goalHistory[key] = entry;
    return DailyStepsSuccess(entry);
  }
}
