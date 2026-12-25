import 'dart:async';

import 'package:fittrack/features/hydration/domain/hydration_entry.dart';
import 'package:fittrack/features/hydration/domain/hydration_goal.dart';
import 'package:fittrack/features/hydration/domain/hydration_repository.dart';

const hydrationUiOwner = '123e4567-e89b-42d3-a456-426614174099';
final hydrationUiNow = DateTime.utc(2026, 12, 9, 12);

/// Shared state permits one fake to back the two independently typed contracts.
class FakeHydrationRepository {
  late final entryRepository = _FakeHydrationEntryRepository(this);
  late final goalRepository = _FakeHydrationGoalRepository(this);

  final records = <HydrationEntry>[];
  HydrationGoal? goal;
  HydrationFailureKind? readEntriesFailure;
  HydrationFailureKind? readGoalFailure;
  HydrationFailureKind? readHistoryFailure;
  List<HydrationEntry> Function(
    int call,
    DateTime? beforeDate,
    String? beforeId,
  )?
  historyPageOverride;
  HydrationFailureKind? writeEntryFailure;
  HydrationFailureKind? editEntryFailure;
  HydrationFailureKind? deleteEntryFailure;
  HydrationFailureKind? writeGoalFailure;
  HydrationEntryDraft? lastEntryDraft;
  Completer<void>? entryCreateGate;
  Completer<void>? goalSaveGate;
  int createCalls = 0;
  int updateCalls = 0;
  int deleteCalls = 0;
  int goalCreateCalls = 0;
  int goalUpdateCalls = 0;
  int historyCalls = 0;
  int lastHistoryPageLength = 0;
  DateTime _time = hydrationUiNow;
  int _id = 10;

  String _newId() =>
      '123e4567-e89b-42d3-a456-426614174${(_id++).toString().padLeft(3, '0')}';

  Future<HydrationResult<HydrationEntry>> createEntry(
    HydrationEntryDraft draft,
  ) async {
    createCalls++;
    lastEntryDraft = draft;
    await entryCreateGate?.future;
    if (writeEntryFailure case final kind?) return HydrationFailure(kind);
    final entry = HydrationEntry(
      id: _newId(),
      userId: hydrationUiOwner,
      amountMl: draft.amountMl,
      consumedDate: draft.consumedDate,
      consumedAt: draft.consumedAt,
      createdAt: _time,
      updatedAt: _time,
    );
    records.add(entry);
    return HydrationSuccess(entry);
  }

  Future<HydrationResult<HydrationEntry>> updateEntry(
    String id,
    HydrationEntryDraft draft, {
    required DateTime expectedUpdatedAt,
  }) async {
    updateCalls++;
    lastEntryDraft = draft;
    if (editEntryFailure case final kind?) return HydrationFailure(kind);
    final index = records.indexWhere((entry) => entry.id == id);
    if (index < 0) return const HydrationFailure(HydrationFailureKind.notFound);
    final prior = records[index];
    if (prior.updatedAt != expectedUpdatedAt) {
      return const HydrationFailure(HydrationFailureKind.conflict);
    }
    final wallClock = DateTime.now().toUtc();
    _time = wallClock.isAfter(prior.updatedAt)
        ? wallClock
        : prior.updatedAt.add(const Duration(seconds: 1));
    final updated = HydrationEntry(
      id: prior.id,
      userId: prior.userId,
      amountMl: draft.amountMl,
      consumedDate: prior.consumedDate,
      consumedAt: prior.consumedAt,
      createdAt: prior.createdAt,
      updatedAt: _time,
    );
    records[index] = updated;
    return HydrationSuccess(updated);
  }

  Future<HydrationResult<void>> deleteEntry(
    String id, {
    required DateTime expectedUpdatedAt,
  }) async {
    deleteCalls++;
    if (deleteEntryFailure case final kind?) return HydrationFailure(kind);
    final index = records.indexWhere(
      (entry) => entry.id == id && entry.updatedAt == expectedUpdatedAt,
    );
    if (index < 0) return const HydrationFailure(HydrationFailureKind.conflict);
    records.removeAt(index);
    return const HydrationSuccess(null);
  }

  Future<HydrationResult<List<HydrationEntry>>> getEntries(
    DateTime date,
  ) async {
    if (readEntriesFailure case final kind?) return HydrationFailure(kind);
    final normalized = DateTime.utc(date.year, date.month, date.day);
    return HydrationSuccess(
      List.unmodifiable(
        records.where((entry) => entry.consumedDate == normalized).toList(),
      ),
    );
  }

  Future<HydrationResult<List<HydrationEntry>>> listHistory({
    DateTime? from,
    DateTime? through,
    DateTime? beforeDate,
    String? beforeId,
    int limit = 30,
  }) async {
    historyCalls++;
    if (readHistoryFailure case final kind?) {
      return HydrationFailure(kind);
    }
    if (historyPageOverride case final override?) {
      return HydrationSuccess(
        List.unmodifiable(override(historyCalls, beforeDate, beforeId)),
      );
    }
    var values = records.where(
      (e) =>
          (from == null ||
              !e.consumedDate.isBefore(
                DateTime.utc(from.year, from.month, from.day),
              )) &&
          (through == null ||
              !e.consumedDate.isAfter(
                DateTime.utc(through.year, through.month, through.day),
              )),
    );
    if (beforeDate != null && beforeId != null) {
      values = values.where(
        (e) =>
            e.consumedDate.isBefore(beforeDate) ||
            (e.consumedDate == beforeDate && e.id.compareTo(beforeId) < 0),
      );
    }
    final page = values.toList()
      ..sort((a, b) {
        final date = b.consumedDate.compareTo(a.consumedDate);
        return date != 0 ? date : b.id.compareTo(a.id);
      });
    final limited = page.take(limit).toList();
    lastHistoryPageLength = limited.length;
    return HydrationSuccess(List.unmodifiable(limited));
  }

  Future<HydrationResult<int>> totalForDate(DateTime date) async {
    final result = await getEntries(date);
    if (result case HydrationFailure<List<HydrationEntry>>(:final kind)) {
      return HydrationFailure(kind);
    }
    return HydrationSuccess(
      (result as HydrationSuccess<List<HydrationEntry>>).value.fold(
        0,
        (sum, entry) => sum + entry.amountMl,
      ),
    );
  }

  Future<HydrationResult<HydrationGoal?>> getGoal() async {
    if (readGoalFailure case final kind?) return HydrationFailure(kind);
    return HydrationSuccess(goal);
  }

  Future<HydrationResult<HydrationGoal>> createGoal(
    HydrationGoalDraft draft,
  ) async {
    goalCreateCalls++;
    await goalSaveGate?.future;
    if (writeGoalFailure case final kind?) return HydrationFailure(kind);
    if (goal != null) {
      return const HydrationFailure(HydrationFailureKind.conflict);
    }
    goal = HydrationGoal(
      userId: hydrationUiOwner,
      targetMl: draft.targetMl,
      createdAt: _time,
      updatedAt: _time,
    );
    return HydrationSuccess(goal!);
  }

  Future<HydrationResult<HydrationGoal>> updateGoal(
    HydrationGoalDraft draft, {
    required DateTime expectedUpdatedAt,
  }) async {
    goalUpdateCalls++;
    await goalSaveGate?.future;
    if (writeGoalFailure case final kind?) return HydrationFailure(kind);
    final prior = goal;
    if (prior == null || prior.updatedAt != expectedUpdatedAt) {
      return const HydrationFailure(HydrationFailureKind.conflict);
    }
    final nextTime = _time.add(const Duration(minutes: 1));
    _time = nextTime.isAfter(prior.updatedAt)
        ? nextTime
        : prior.updatedAt.add(const Duration(minutes: 1));
    goal = HydrationGoal(
      userId: prior.userId,
      targetMl: draft.targetMl,
      createdAt: prior.createdAt,
      updatedAt: _time,
    );
    return HydrationSuccess(goal!);
  }
}

class _FakeHydrationEntryRepository implements HydrationEntryRepository {
  const _FakeHydrationEntryRepository(this.state);
  final FakeHydrationRepository state;
  @override
  Future<HydrationResult<HydrationEntry>> create(HydrationEntryDraft draft) =>
      state.createEntry(draft);
  @override
  Future<HydrationResult<HydrationEntry>> update(
    String id,
    HydrationEntryDraft draft, {
    required DateTime expectedUpdatedAt,
  }) => state.updateEntry(id, draft, expectedUpdatedAt: expectedUpdatedAt);
  @override
  Future<HydrationResult<void>> delete(
    String id, {
    required DateTime expectedUpdatedAt,
  }) => state.deleteEntry(id, expectedUpdatedAt: expectedUpdatedAt);
  @override
  Future<HydrationResult<List<HydrationEntry>>> getForDate(DateTime date) =>
      state.getEntries(date);
  @override
  Future<HydrationResult<List<HydrationEntry>>> listHistory({
    DateTime? from,
    DateTime? through,
    DateTime? beforeDate,
    String? beforeId,
    int limit = 30,
  }) => state.listHistory(
    from: from,
    through: through,
    beforeDate: beforeDate,
    beforeId: beforeId,
    limit: limit,
  );
  @override
  Future<HydrationResult<int>> totalForDate(DateTime date) =>
      state.totalForDate(date);
}

class _FakeHydrationGoalRepository implements HydrationGoalRepository {
  const _FakeHydrationGoalRepository(this.state);
  final FakeHydrationRepository state;
  @override
  Future<HydrationResult<HydrationGoal?>> getCurrent() => state.getGoal();
  @override
  Future<HydrationResult<HydrationGoal>> create(HydrationGoalDraft draft) =>
      state.createGoal(draft);
  @override
  Future<HydrationResult<HydrationGoal>> update(
    HydrationGoalDraft draft, {
    required DateTime expectedUpdatedAt,
  }) => state.updateGoal(draft, expectedUpdatedAt: expectedUpdatedAt);
}
