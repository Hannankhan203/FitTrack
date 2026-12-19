import 'dart:async';

import 'package:fittrack/features/cardio/domain/cardio_activity.dart';
import 'package:fittrack/features/cardio/domain/cardio_activity_repository.dart';
import 'package:fittrack/features/cardio/domain/cardio_analytics.dart';

const cardioTestOwner = '123e4567-e89b-42d3-a456-426614174099';

class FakeCardioActivityRepository implements CardioActivityRepository {
  FakeCardioActivityRepository({
    this.ownerId = cardioTestOwner,
    DateTime Function()? clock,
    List<CardioActivity> initial = const [],
  }) : clock = clock ?? DateTime.now,
       activities = [...initial];

  final String ownerId;
  final DateTime Function() clock;
  final List<CardioActivity> activities;
  int createCalls = 0;
  int updateCalls = 0;
  int getCalls = 0;
  int deleteCalls = 0;
  int listCalls = 0;
  int analyticsCalls = 0;
  CardioFailureKind? createFailure;
  CardioFailureKind? updateFailure;
  CardioFailureKind? getFailure;
  CardioFailureKind? deleteFailure;
  CardioFailureKind? listFailure;
  CardioFailureKind? analyticsFailure;
  Completer<void>? createGate;
  Completer<void>? listGate;
  Completer<void>? analyticsGate;
  int? failListOnCall;
  final List<(DateTime?, DateTime?)> analyticsQueries = [];
  final List<Completer<CardioResult<CardioAnalytics>>> analyticsResponses = [];
  final List<CardioListQuery> listQueries = [];
  int _sequence = 0;

  @override
  Future<CardioResult<CardioAnalytics>> analytics({
    DateTime? from,
    DateTime? through,
  }) async {
    analyticsCalls++;
    analyticsQueries.add((from, through));
    if (analyticsResponses.length >= analyticsCalls) {
      return analyticsResponses[analyticsCalls - 1].future;
    }
    await analyticsGate?.future;
    if (analyticsFailure case final failure?) return CardioFailure(failure);
    final values = activities
        .where(
          (activity) =>
              activity.ownerUserId == ownerId &&
              (from == null || !activity.activityAt.isBefore(from.toUtc())) &&
              (through == null ||
                  activity.activityAt.isBefore(through.toUtc())),
        )
        .toList();
    final byType = <CardioActivityType, List<CardioActivity>>{};
    for (final activity in values) {
      byType.putIfAbsent(activity.activityType, () => []).add(activity);
    }
    CardioMetricTotal metric(Iterable<num?> input) {
      final present = input.whereType<num>().toList();
      return CardioMetricTotal(
        value: present.fold<num>(0, (sum, value) => sum + value),
        recordedCount: present.length,
      );
    }

    final summary = CardioAnalytics(
      activityCount: values.length,
      durationSeconds: values.fold(
        0,
        (sum, activity) => sum + activity.durationSeconds,
      ),
      distance: metric(values.map((activity) => activity.distanceKm)),
      calories: metric(values.map((activity) => activity.caloriesBurnedKcal)),
      byType: byType.entries
          .map(
            (entry) => CardioActivityTypeAnalytics(
              activityType: entry.key,
              activityCount: entry.value.length,
              durationSeconds: entry.value.fold(
                0,
                (sum, activity) => sum + activity.durationSeconds,
              ),
              distance: metric(
                entry.value.map((activity) => activity.distanceKm),
              ),
              calories: metric(
                entry.value.map((activity) => activity.caloriesBurnedKcal),
              ),
            ),
          )
          .toList(),
    );
    return CardioSuccess(summary);
  }

  @override
  Future<CardioResult<CardioActivity>> create(CardioActivityDraft draft) async {
    createCalls++;
    await createGate?.future;
    if (createFailure case final failure?) return CardioFailure(failure);
    final now = clock().toUtc();
    final id = '123e4567-e89b-42d3-a456-426614174${100 + _sequence++}';
    final activity = CardioActivity(
      id: id,
      ownerUserId: ownerId,
      activityType: draft.activityType,
      activityAt: draft.activityAt,
      durationSeconds: draft.durationSeconds,
      distanceKm: draft.distanceKm,
      caloriesBurnedKcal: draft.caloriesBurnedKcal,
      title: draft.title,
      notes: draft.notes,
      exerciseReference: draft.exerciseReference,
      exerciseNameSnapshot: draft.exerciseNameSnapshot,
      createdAt: now,
      updatedAt: now,
    );
    activities.add(activity);
    return CardioSuccess(activity);
  }

  @override
  Future<CardioResult<CardioActivity?>> get(String id) async {
    getCalls++;
    if (getFailure case final failure?) return CardioFailure(failure);
    return CardioSuccess(_owned(id));
  }

  @override
  Future<CardioResult<CardioActivity>> update(
    String id,
    CardioActivityDraft draft,
  ) async {
    updateCalls++;
    if (updateFailure case final failure?) return CardioFailure(failure);
    final current = _owned(id);
    if (current == null) return const CardioFailure(CardioFailureKind.notFound);
    final now = clock().toUtc();
    final updated = CardioActivity(
      id: current.id,
      ownerUserId: current.ownerUserId,
      activityType: draft.activityType,
      activityAt: draft.activityAt,
      durationSeconds: draft.durationSeconds,
      distanceKm: draft.distanceKm,
      caloriesBurnedKcal: draft.caloriesBurnedKcal,
      title: draft.title,
      notes: draft.notes,
      exerciseReference: draft.exerciseReference,
      exerciseNameSnapshot: draft.exerciseNameSnapshot,
      createdAt: current.createdAt,
      updatedAt: now.isBefore(current.createdAt) ? current.createdAt : now,
    );
    activities[activities.indexWhere((value) => value.id == id)] = updated;
    return CardioSuccess(updated);
  }

  @override
  Future<CardioResult<void>> delete(String id) async {
    deleteCalls++;
    if (deleteFailure case final failure?) return CardioFailure(failure);
    final index = activities.indexWhere(
      (activity) => activity.id == id && activity.ownerUserId == ownerId,
    );
    if (index < 0) return const CardioFailure(CardioFailureKind.notFound);
    activities.removeAt(index);
    return const CardioSuccess(null);
  }

  @override
  Future<CardioResult<List<CardioActivity>>> list({
    CardioActivityType? activityType,
    DateTime? from,
    DateTime? through,
    CardioActivity? before,
    int limit = 20,
  }) async {
    listCalls++;
    listQueries.add(
      CardioListQuery(
        activityType: activityType,
        from: from,
        through: through,
        before: before,
        limit: limit,
      ),
    );
    await listGate?.future;
    final failure = failListOnCall == null || failListOnCall == listCalls
        ? listFailure
        : null;
    if (failure != null) return CardioFailure(failure);
    final values =
        activities.where((activity) {
          if (activity.ownerUserId != ownerId) return false;
          if (activityType != null && activity.activityType != activityType) {
            return false;
          }
          if (from != null && activity.activityAt.isBefore(from.toUtc())) {
            return false;
          }
          if (through != null &&
              !activity.activityAt.isBefore(through.toUtc())) {
            return false;
          }
          if (before != null) {
            if (activity.activityAt.isAfter(before.activityAt)) return false;
            if (activity.activityAt.isAtSameMomentAs(before.activityAt) &&
                activity.id.compareTo(before.id) >= 0) {
              return false;
            }
          }
          return true;
        }).toList()..sort((a, b) {
          final date = b.activityAt.compareTo(a.activityAt);
          return date == 0 ? b.id.compareTo(a.id) : date;
        });
    return CardioSuccess(List.unmodifiable(values.take(limit)));
  }

  CardioActivity? _owned(String id) {
    for (final activity in activities) {
      if (activity.id == id && activity.ownerUserId == ownerId) {
        return activity;
      }
    }
    return null;
  }
}

class CardioListQuery {
  const CardioListQuery({
    required this.activityType,
    required this.from,
    required this.through,
    required this.before,
    required this.limit,
  });

  final CardioActivityType? activityType;
  final DateTime? from;
  final DateTime? through;
  final CardioActivity? before;
  final int limit;
}
