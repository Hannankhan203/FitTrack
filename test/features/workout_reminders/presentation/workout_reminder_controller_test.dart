import 'dart:async';

import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/cardio/domain/cardio_activity.dart';
import 'package:fittrack/features/cardio/domain/cardio_activity_repository.dart';
import 'package:fittrack/features/cardio/domain/cardio_analytics.dart';
import 'package:fittrack/features/progress/domain/tracking_schedule.dart';
import 'package:fittrack/features/settings/domain/tracking_schedule_preference.dart';
import 'package:fittrack/features/settings/presentation/tracking_preferences_controller.dart';
import 'package:fittrack/features/workout_reminders/data/method_channel_workout_reminder_service.dart';
import 'package:fittrack/features/workout_reminders/domain/workout_reminder_repository.dart';
import 'package:fittrack/features/workout_reminders/domain/workout_reminder_settings.dart';
import 'package:fittrack/features/workout_reminders/presentation/workout_reminder_controller.dart';
import 'package:fittrack/features/workout_reminders/presentation/workout_reminder_scope.dart';
import 'package:fittrack/features/workouts/domain/workout_models.dart';
import 'package:fittrack/features/workouts/domain/workout_repositories.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../fakes/fake_auth_repository.dart';
import '../support/fake_workout_reminder_repository.dart';

const _ownerA = '123e4567-e89b-42d3-a456-426614174001';
const _ownerB = '123e4567-e89b-42d3-a456-426614174002';

class _FakeWorkoutHistoryRepository implements WorkoutHistoryRepository {
  List<WorkoutSession> sessions = <WorkoutSession>[];
  WorkoutFailureKind? historyFailure;
  int historyCalls = 0;

  @override
  Future<WorkoutResult<List<WorkoutSession>>> history({
    WorkoutSessionStatus? status,
    DateTime? from,
    DateTime? through,
    WorkoutSession? before,
    int limit = 20,
  }) async {
    historyCalls++;
    if (historyFailure case final failure?) {
      return WorkoutFailure<List<WorkoutSession>>(failure);
    }
    final filtered = sessions.where((session) {
      if (status != null && session.status != status) return false;
      final stamp = session.startedAt;
      if (from != null && stamp.isBefore(from)) return false;
      if (through != null && stamp.isAfter(through)) return false;
      return true;
    }).toList();
    return WorkoutSuccess<List<WorkoutSession>>(filtered);
  }

  @override
  Future<WorkoutResult<List<WorkoutSessionExercise>>> exercisesForSessions(
    List<String> sessionIds,
  ) async => const WorkoutSuccess<List<WorkoutSessionExercise>>(
    <WorkoutSessionExercise>[],
  );

  @override
  Future<WorkoutResult<List<WorkoutPreviousPerformance>>> previousPerformance(
    String sessionId,
  ) async => const WorkoutSuccess<List<WorkoutPreviousPerformance>>(
    <WorkoutPreviousPerformance>[],
  );
}

class _FakeCardioActivityRepository implements CardioActivityRepository {
  List<CardioActivity> activities = <CardioActivity>[];
  CardioFailureKind? listFailure;
  int listCalls = 0;

  @override
  Future<CardioResult<List<CardioActivity>>> list({
    CardioActivityType? activityType,
    DateTime? from,
    DateTime? through,
    CardioActivity? before,
    int limit = 20,
  }) async {
    listCalls++;
    if (listFailure case final failure?) {
      return CardioFailure<List<CardioActivity>>(failure);
    }
    final filtered = activities.where((activity) {
      if (activityType != null && activity.activityType != activityType) {
        return false;
      }
      if (from != null && activity.activityAt.isBefore(from)) return false;
      if (through != null && !activity.activityAt.isBefore(through)) {
        return false;
      }
      return true;
    }).toList();
    return CardioSuccess<List<CardioActivity>>(filtered);
  }

  @override
  Future<CardioResult<CardioAnalytics>> analytics({
    DateTime? from,
    DateTime? through,
  }) => throw UnimplementedError();

  @override
  Future<CardioResult<CardioActivity>> create(CardioActivityDraft draft) =>
      throw UnimplementedError();

  @override
  Future<CardioResult<void>> delete(String id) => throw UnimplementedError();

  @override
  Future<CardioResult<CardioActivity?>> get(String id) =>
      throw UnimplementedError();

  @override
  Future<CardioResult<CardioActivity>> update(
    String id,
    CardioActivityDraft draft,
  ) => throw UnimplementedError();
}

class _FakeTrackingScheduleRepository
    implements TrackingSchedulePreferencesRepository {
  _FakeTrackingScheduleRepository({this._userId});

  final StreamController<String?> _authChanges =
      StreamController<String?>.broadcast();
  final String? _userId;
  TrackingScheduleFailureKind? nextLoadFailure;
  final List<TrackingScheduleEntry> savedEntries = <TrackingScheduleEntry>[];
  int _idCounter = 1;

  void dispose() {
    _authChanges.close();
  }

  @override
  String? get currentUserId => _userId;

  @override
  Stream<String?> get authenticatedUserChanges => _authChanges.stream;

  @override
  Future<TrackingScheduleResult<TrackingScheduleHistory>> loadHistory() async {
    final owner = _userId;
    if (owner == null) {
      return const TrackingScheduleFailure(
        TrackingScheduleFailureKind.unauthenticated,
      );
    }
    if (nextLoadFailure case final failure?) {
      return TrackingScheduleFailure(failure);
    }
    return TrackingScheduleSuccess(
      TrackingScheduleHistory.fromEntries(
        savedEntries.where((entry) => entry.userId == owner),
      ),
    );
  }

  @override
  Future<TrackingScheduleResult<TrackingScheduleEntry>> savePreference({
    required TrackingScheduleCategory category,
    required TrackingSchedule schedule,
    required DateTime effectiveFrom,
  }) async {
    final owner = _userId;
    if (owner == null) {
      return const TrackingScheduleFailure(
        TrackingScheduleFailureKind.unauthenticated,
      );
    }
    final now = DateTime.utc(2026, 12, 30, 10);
    final suffix = (_idCounter++).toString().padLeft(12, '0');
    final entry = TrackingScheduleEntry(
      id: '523e4567-e89b-42d3-a456-$suffix',
      userId: owner,
      category: category,
      schedule: schedule,
      createdAt: now,
      updatedAt: now,
    );
    savedEntries.removeWhere(
      (existing) =>
          existing.userId == owner &&
          existing.category == category &&
          existing.effectiveFrom == entry.effectiveFrom,
    );
    savedEntries.add(entry);
    return TrackingScheduleSuccess(entry);
  }

  @override
  Future<TrackingScheduleResult<TrackingScheduleEntry>> clearPreference({
    required TrackingScheduleCategory category,
    required DateTime effectiveFrom,
  }) => savePreference(
    category: category,
    schedule: UnconfiguredTrackingSchedule.fromDate(effectiveFrom),
    effectiveFrom: effectiveFrom,
  );
}

WorkoutSession _completedWorkout({
  required String id,
  required String ownerId,
  required DateTime completedAtLocal,
}) => WorkoutSession(
  id: id,
  ownerId: ownerId,
  name: 'Upper Body',
  startedAt: completedAtLocal.subtract(const Duration(minutes: 45)),
  completedAt: completedAtLocal,
  status: WorkoutSessionStatus.completed,
);

CardioActivity _cardioActivity({
  required String id,
  required String ownerUserId,
  required DateTime activityAtLocal,
}) => CardioActivity(
  id: id,
  ownerUserId: ownerUserId,
  activityType: CardioActivityType.running,
  activityAt: activityAtLocal,
  durationSeconds: 1800,
  createdAt: activityAtLocal,
  updatedAt: activityAtLocal,
);

void main() {
  group('WorkoutReminderController', () {
    test('initializes owner state cleanly, handles unavailable platform, and never auto-prompts permission', () async {
      final now = DateTime(2026, 12, 30, 10, 0);
      final reminderRepo = FakeWorkoutReminderRepository(now: () => now)
        ..preservedSettingsByOwner[_ownerA] = WorkoutReminderSettings(
          masterEnabled: true,
          startMinuteOfDay: 480,
          endMinuteOfDay: 1140,
          remindersPerDay: 4,
          minSpacingMinutes: 120,
          weekdays: const <int>[1, 3, 5],
        );
      final workoutRepo = _FakeWorkoutHistoryRepository();
      final cardioRepo = _FakeCardioActivityRepository();

      final controller = WorkoutReminderController(
        repository: reminderRepo,
        workoutHistoryRepository: workoutRepo,
        cardioRepository: cardioRepo,
        now: () => now,
      );
      addTearDown(controller.dispose);

      expect(controller.status, WorkoutReminderControllerStatus.initial);
      await controller.syncOwner(_ownerA);

      expect(controller.status, WorkoutReminderControllerStatus.ready);
      expect(controller.activeOwnerUserId, _ownerA);
      expect(controller.settings.masterEnabled, isTrue);
      expect(controller.settings.remindersPerDay, 4);
      expect(controller.settings.weekdays, {1, 3, 5});
      expect(controller.isCompletedToday, isFalse);
      expect(controller.completionSnapshot?.completed, isFalse);
      expect(reminderRepo.requestPermissionCalls, 0);

      final unsupportedController = WorkoutReminderController(
        repository: const UnavailableWorkoutReminderRepository(),
      );
      addTearDown(unsupportedController.dispose);
      await unsupportedController.syncOwner(_ownerA);
      expect(
        unsupportedController.status,
        WorkoutReminderControllerStatus.unavailable,
      );
    });

    test('auth binding ignores initializing and unavailable, cancels on signOut, and isolates owner A -> B -> A', () async {
      final authRepo = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
        initialUserId: _ownerA,
      );
      final authController = AuthSessionController(authRepo);
      final now = DateTime(2026, 12, 30, 10, 0);
      final reminderRepo = FakeWorkoutReminderRepository(now: () => now)
        ..preservedSettingsByOwner[_ownerA] = WorkoutReminderSettings(
          masterEnabled: true,
          remindersPerDay: 5,
          weekdays: const <int>[1, 3, 5],
        )
        ..preservedSettingsByOwner[_ownerB] = WorkoutReminderSettings(
          masterEnabled: true,
          remindersPerDay: 2,
          weekdays: const <int>[2, 4],
        );

      final controller = WorkoutReminderController(
        repository: reminderRepo,
        now: () => now,
      );
      addTearDown(() {
        controller.dispose();
        authController.dispose();
      });

      controller.bindAuthController(authController);
      // AuthSessionStatus.initializing must not call signOut() prematurely.
      expect(reminderRepo.signOutCalls, 0);

      await authController.start();
      await controller.waitForPendingOperations();

      expect(controller.activeOwnerUserId, _ownerA);
      expect(controller.settings.remindersPerDay, 5);
      expect(reminderRepo.signOutCalls, 0);

      // AuthSessionStatus.unavailable must preserve active owner.
      authRepo.emitSession(AuthSessionStatus.unavailable, userId: _ownerA);
      await Future<void>.delayed(Duration.zero);
      await controller.waitForPendingOperations();
      expect(controller.activeOwnerUserId, _ownerA);
      expect(reminderRepo.signOutCalls, 0);

      // Switch to ownerB clears ownerA runtime state and restores ownerB settings.
      authRepo.emitSession(AuthSessionStatus.authenticated, userId: _ownerB);
      await Future<void>.delayed(Duration.zero);
      await controller.waitForPendingOperations();
      expect(controller.activeOwnerUserId, _ownerB);
      expect(controller.settings.remindersPerDay, 2);
      expect(controller.settings.weekdays, {2, 4});

      // Explicit sign-out calls native signOut and clears destination/owner state.
      authRepo.emitSession(AuthSessionStatus.unauthenticated);
      await Future<void>.delayed(Duration.zero);
      await controller.waitForPendingOperations();
      expect(reminderRepo.signOutCalls, 1);
      expect(controller.activeOwnerUserId, isNull);
      expect(controller.settings, const WorkoutReminderSettings.defaults());

      // Re-signing into ownerA restores dormant ownerA preferences.
      authRepo.emitSession(AuthSessionStatus.authenticated, userId: _ownerA);
      await Future<void>.delayed(Duration.zero);
      await controller.waitForPendingOperations();
      expect(controller.activeOwnerUserId, _ownerA);
      expect(controller.settings.remindersPerDay, 5);
    });

    test('syncs Training fixed weekdays and Monday transitions, keeps unconfigured/flexible inactive, and preserves native schedule when tracking uninitialized or failed', () async {
      // Wednesday 2026-12-30 -> current week Monday is 2026-12-28, next Monday is 2027-01-04.
      final now = DateTime(2026, 12, 30, 10, 0);
      final reminderRepo = FakeWorkoutReminderRepository(now: () => now)
        ..preservedSettingsByOwner[_ownerA] = WorkoutReminderSettings(
          masterEnabled: true,
          weekdays: const <int>[1, 3, 5],
        );
      final trackingRepo = _FakeTrackingScheduleRepository(userId: _ownerA);
      trackingRepo.savedEntries.addAll(<TrackingScheduleEntry>[
        TrackingScheduleEntry(
          id: '523e4567-e89b-42d3-a456-000000000001',
          userId: _ownerA,
          category: TrackingScheduleCategory.training,
          schedule: FixedWeekdaysTrackingSchedule(
            weekdays: const <int>{1, 3, 5},
            effectiveFrom: DateTime(2026, 12, 28),
          ),
          createdAt: now.toUtc(),
          updatedAt: now.toUtc(),
        ),
        TrackingScheduleEntry(
          id: '523e4567-e89b-42d3-a456-000000000002',
          userId: _ownerA,
          category: TrackingScheduleCategory.training,
          schedule: FixedWeekdaysTrackingSchedule(
            weekdays: const <int>{2, 4, 6},
            effectiveFrom: DateTime(2027, 1, 4),
          ),
          createdAt: now.toUtc(),
          updatedAt: now.toUtc(),
        ),
      ]);

      final trackingController = TrackingPreferencesController(
        trackingRepo,
        clock: () => now,
      );
      final controller = WorkoutReminderController(
        repository: reminderRepo,
        now: () => now,
      );
      addTearDown(() {
        controller.dispose();
        trackingController.dispose();
        trackingRepo.dispose();
      });

      await controller.syncOwner(_ownerA);
      controller.bindTrackingPreferencesController(trackingController);
      await controller.waitForPendingOperations();

      // TrackingPreferencesController is not initialized yet -> must not wipe native [1, 3, 5].
      expect(reminderRepo.syncWeekdayScheduleCalls, 0);
      expect(controller.settings.weekdays, {1, 3, 5});

      // Transient tracking load failure must not wipe existing native schedule either.
      trackingRepo.nextLoadFailure = TrackingScheduleFailureKind.unavailable;
      await trackingController.load();
      await controller.waitForPendingOperations();
      expect(reminderRepo.syncWeekdayScheduleCalls, 0);
      expect(controller.settings.weekdays, {1, 3, 5});

      // Clean load pushes current week [1,3,5] plus Monday-effective future [2,4,6].
      trackingRepo.nextLoadFailure = null;
      await trackingController.load(force: true);
      await controller.waitForPendingOperations();
      expect(reminderRepo.syncWeekdayScheduleCalls, 1);
      expect(reminderRepo.syncedWeekdaySchedulesLog.single.weekdays, {1, 3, 5});
      expect(controller.settings.weekdays, {1, 3, 5});
      expect(controller.effectiveWeekdaysForDate(DateTime(2026, 12, 30)), {
        1,
        3,
        5,
      });
      expect(controller.effectiveWeekdaysForDate(DateTime(2027, 1, 4)), {
        2,
        4,
        6,
      });

      // Switching Training to flexibleWeekly or unconfigured keeps weekday reminders inactive.
      trackingRepo.savedEntries
        ..clear()
        ..add(
          TrackingScheduleEntry(
            id: '523e4567-e89b-42d3-a456-000000000003',
            userId: _ownerA,
            category: TrackingScheduleCategory.training,
            schedule: FlexibleWeeklyTrackingSchedule(
              daysPerWeek: 3,
              effectiveFrom: DateTime(2026, 12, 28),
            ),
            createdAt: now.toUtc(),
            updatedAt: now.toUtc(),
          ),
        );
      await trackingController.load(force: true);
      await controller.waitForPendingOperations();
      expect(controller.settings.weekdays, isEmpty);
      expect(controller.effectiveWeekdaysForDate(now), isEmpty);

      // Unconfigured clears weekdays as well.
      trackingRepo.savedEntries.clear();
      await trackingController.load(force: true);
      await controller.waitForPendingOperations();
      expect(controller.settings.weekdays, isEmpty);
    });

    test('completion sync evaluates gym workouts, cardio activities, deletion re-check, and preserves unknown state on repo failure', () async {
      final now = DateTime(2026, 12, 30, 14, 0); // Wednesday
      final reminderRepo = FakeWorkoutReminderRepository(now: () => now)
        ..preservedSettingsByOwner[_ownerA] = WorkoutReminderSettings(
          masterEnabled: true,
          weekdays: const <int>[3], // Wednesday
        );
      final workoutRepo = _FakeWorkoutHistoryRepository();
      final cardioRepo = _FakeCardioActivityRepository();

      final controller = WorkoutReminderController(
        repository: reminderRepo,
        workoutHistoryRepository: workoutRepo,
        cardioRepository: cardioRepo,
        now: () => now,
      );
      addTearDown(controller.dispose);

      // Initial startup sees 0 workouts and 0 cardio -> authoritative completed=false.
      await controller.syncOwner(_ownerA);
      expect(controller.isCompletedToday, isFalse);
      expect(controller.completionSnapshot?.completed, isFalse);
      expect(controller.hasPendingAlarm, isTrue);

      // Repo read failure preserves unknown state without fabricating completed=false.
      workoutRepo.historyFailure = WorkoutFailureKind.unavailable;
      final syncCallsBeforeFailure = reminderRepo.syncCompletionSnapshotCalls;
      await controller.syncCompletionIfPresent();
      expect(reminderRepo.syncCompletionSnapshotCalls, syncCallsBeforeFailure);

      // Even if one source fails, a confirmed completed cardio activity still syncs true!
      cardioRepo.activities.add(
        _cardioActivity(
          id: '223e4567-e89b-42d3-a456-426614174011',
          ownerUserId: _ownerA,
          activityAtLocal: DateTime(2026, 12, 30, 11, 30),
        ),
      );
      await controller.syncCompletionIfPresent();
      expect(controller.isCompletedToday, isTrue);
      expect(controller.planReason, WorkoutPlanReason.completedToday);
      expect(controller.hasPendingAlarm, isFalse);

      // Deleting the cardio activity with workout failure still unknown -> does NOT fabricate false.
      cardioRepo.activities.clear();
      final syncCallsBeforeDeleteFail =
          reminderRepo.syncCompletionSnapshotCalls;
      await controller.syncCompletionIfPresent();
      expect(
        reminderRepo.syncCompletionSnapshotCalls,
        syncCallsBeforeDeleteFail,
      );
      expect(controller.isCompletedToday, isTrue);

      // Once workout repo recovers with 0 sessions, deletion re-evaluation clears completedToday to false.
      workoutRepo.historyFailure = null;
      await controller.syncCompletionIfPresent();
      expect(controller.isCompletedToday, isFalse);
      expect(controller.completionSnapshot?.completed, isFalse);
      expect(controller.hasPendingAlarm, isTrue);

      // Gym workout completed today suppresses reminders too.
      workoutRepo.sessions.add(
        _completedWorkout(
          id: '323e4567-e89b-42d3-a456-426614174022',
          ownerId: _ownerA,
          completedAtLocal: DateTime(2026, 12, 30, 13, 0),
        ),
      );
      await controller.syncCompletionIfPresent();
      expect(controller.isCompletedToday, isTrue);
      expect(controller.planReason, WorkoutPlanReason.completedToday);
    });

    test('midnight-crossing workout belongs to startedAt date and does not suppress today reminders', () async {
      final now = DateTime(2026, 12, 30, 10, 0);
      final reminderRepo = FakeWorkoutReminderRepository(now: () => now)
        ..preservedSettingsByOwner[_ownerA] = WorkoutReminderSettings(
          masterEnabled: true,
          weekdays: const <int>[3],
        );
      final yesterdayStart = DateTime(2026, 12, 29, 23, 50);
      final todayFinish = DateTime(2026, 12, 30, 0, 15);
      final overnightSession = WorkoutSession(
        id: '323e4567-e89b-42d3-a456-426614174031',
        ownerId: _ownerA,
        name: 'Late Night Lift',
        startedAt: yesterdayStart,
        completedAt: todayFinish,
        status: WorkoutSessionStatus.completed,
      );
      final workoutRepo = _FakeWorkoutHistoryRepository()
        ..sessions.add(overnightSession);
      final controller = WorkoutReminderController(
        repository: reminderRepo,
        workoutHistoryRepository: workoutRepo,
        now: () => now,
      );
      addTearDown(controller.dispose);

      // Authoritative repository evaluation must ignore sessions started yesterday.
      await controller.syncOwner(_ownerA);
      expect(controller.isCompletedToday, isFalse);
      expect(controller.completionSnapshot?.completed, isFalse);
      expect(controller.hasPendingAlarm, isTrue);

      // Explicit mutation sync passing startedAt localDate is also ignored for today.
      final startedYesterdaySync = await controller.syncCompletionIfPresent(
        ownerUserId: overnightSession.ownerId,
        localDate: overnightSession.startedAt.toLocal(),
        knownCompleted: true,
      );
      expect(startedYesterdaySync, isNull);
      expect(controller.isCompletedToday, isFalse);

      // A completed workout actually started today marks today completed.
      workoutRepo.sessions.add(
        _completedWorkout(
          id: '323e4567-e89b-42d3-a456-426614174032',
          ownerId: _ownerA,
          completedAtLocal: DateTime(2026, 12, 30, 0, 45),
        ),
      );
      await controller.syncCompletionIfPresent();
      expect(controller.isCompletedToday, isTrue);
      expect(controller.planReason, WorkoutPlanReason.completedToday);
      expect(controller.hasPendingAlarm, isFalse);
    });

    test('rejects stale owner switches, non-today dates, midnight rollovers, and older completion timestamps', () async {
      var fakeNow = DateTime(2026, 12, 30, 15, 0);
      final reminderRepo = FakeWorkoutReminderRepository(now: () => fakeNow);
      final controller = WorkoutReminderController(
        repository: reminderRepo,
        now: () => fakeNow,
      );
      addTearDown(controller.dispose);

      await controller.syncOwner(_ownerA, syncScheduleAndCompletion: false);

      // Non-today date request is ignored without syncing to native.
      final pastResult = await controller.syncCompletionIfPresent(
        localDate: DateTime(2026, 12, 29, 12, 0),
        knownCompleted: true,
      );
      expect(pastResult, isNull);
      expect(reminderRepo.syncCompletionSnapshotCalls, 0);

      // Older timestamp than existing snapshot is rejected.
      await controller.syncCompletionIfPresent(
        knownCompleted: true,
        capturedAtEpochMs: 2000,
      );
      expect(controller.isCompletedToday, isTrue);
      final staleTsResult = await controller.syncCompletionIfPresent(
        knownCompleted: false,
        capturedAtEpochMs: 1000,
      );
      expect(staleTsResult, isNull);
      expect(controller.isCompletedToday, isTrue);

      // Owner switch mid-query discards stale completion response.
      final queryCompleter = Completer<bool?>();
      final ownerSwitchPending = controller.syncCompletionIfPresent(
        completionQuery: (_, _) => queryCompleter.future,
      );
      unawaited(
        controller.syncOwner(_ownerB, syncScheduleAndCompletion: false),
      );
      queryCompleter.complete(true);
      await ownerSwitchPending;
      await controller.waitForPendingOperations();

      expect(controller.activeOwnerUserId, _ownerB);
      expect(controller.isCompletedToday, isFalse);

      // Cross-midnight rollover prevents yesterday's query from marking today completed.
      final midnightQuery = Completer<bool?>();
      final midnightFuture = controller.syncCompletionIfPresent(
        completionQuery: (_, _) {
          fakeNow = DateTime(2026, 12, 31, 0, 1);
          return midnightQuery.future;
        },
      );
      midnightQuery.complete(true);
      expect(await midnightFuture, isNull);
      expect(controller.isCompletedToday, isFalse);
    });

    test('settings mutations reflect native response strictly and surface scheduling/storage failures cleanly', () async {
      final now = DateTime(2026, 12, 30, 10, 0);
      final reminderRepo = FakeWorkoutReminderRepository(now: () => now)
        ..preservedSettingsByOwner[_ownerA] = WorkoutReminderSettings(
          masterEnabled: true,
          weekdays: const <int>[3],
        );
      final controller = WorkoutReminderController(
        repository: reminderRepo,
        now: () => now,
      );
      addTearDown(controller.dispose);

      await controller.syncOwner(_ownerA, syncScheduleAndCompletion: false);

      // Invalid settings rejected locally before calling repository.
      final invalid = WorkoutReminderSettings(
        startMinuteOfDay: 1200,
        endMinuteOfDay: 600,
        allowInvalid: true,
      );
      final invalidResult = await controller.saveSettings(invalid);
      expect(
        invalidResult,
        isA<WorkoutReminderFailure<WorkoutReminderState>>().having(
          (f) => f.kind,
          'kind',
          WorkoutReminderFailureKind.invalidSettings,
        ),
      );
      expect(reminderRepo.saveSettingsCalls, 0);

      // Native scheduling_failed sets error state and keeps partial state details.
      reminderRepo.saveFailure = WorkoutReminderFailureKind.schedulingFailed;
      final next = controller.settings.copyWith(
        remindersPerDay: 5,
        minSpacingMinutes: 60,
      );
      final schedResult = await controller.saveSettings(next);
      expect(
        schedResult,
        isA<WorkoutReminderFailure<WorkoutReminderState>>().having(
          (f) => f.kind,
          'kind',
          WorkoutReminderFailureKind.schedulingFailed,
        ),
      );
      expect(controller.status, WorkoutReminderControllerStatus.error);
      expect(
        controller.scheduleStatus,
        WorkoutScheduleSyncStatus.scheduleFailed,
      );
      expect(controller.settings.remindersPerDay, 5);

      // Clear failure and recover via setMasterEnabled / cancelPendingReminders / loadSettings.
      reminderRepo.saveFailure = null;
      await controller.setMasterEnabled(false);
      expect(controller.status, WorkoutReminderControllerStatus.ready);
      expect(controller.settings.masterEnabled, isFalse);

      await controller.cancelPendingReminders();
      expect(controller.hasPendingAlarm, isFalse);

      await controller.loadSettings();
      expect(controller.status, WorkoutReminderControllerStatus.ready);
    });

    test('saveSettings enforces dynamic capacity before calling repository while accepting exact capacity and normalized master/weekday updates', () async {
      final now = DateTime(2026, 12, 30, 10, 0);
      final reminderRepo = FakeWorkoutReminderRepository(now: () => now)
        ..preservedSettingsByOwner[_ownerA] = WorkoutReminderSettings(
          masterEnabled: false,
          startMinuteOfDay: 540,
          endMinuteOfDay: 1200, // 09:00-20:00 -> max 8
          remindersPerDay: 8,
          weekdays: const <int>[1, 3],
        );
      final trackingRepo = _FakeTrackingScheduleRepository(userId: _ownerA);
      trackingRepo.savedEntries.add(
        TrackingScheduleEntry(
          id: '523e4567-e89b-42d3-a456-000000000010',
          userId: _ownerA,
          category: TrackingScheduleCategory.training,
          schedule: FixedWeekdaysTrackingSchedule(
            weekdays: const <int>{2, 4},
            effectiveFrom: DateTime(2026, 12, 28),
          ),
          createdAt: now.toUtc(),
          updatedAt: now.toUtc(),
        ),
      );
      final trackingController = TrackingPreferencesController(
        trackingRepo,
        clock: () => now,
      );
      await trackingController.load();

      final controller = WorkoutReminderController(
        repository: reminderRepo,
        now: () => now,
      );
      addTearDown(() {
        controller.dispose();
        trackingController.dispose();
        trackingRepo.dispose();
      });

      await controller.syncOwner(_ownerA, syncScheduleAndCompletion: false);
      expect(controller.settings.remindersPerDay, 8);

      // Count above effective capacity (9 > 8) fails locally before repository invocation.
      final oversized = WorkoutReminderSettings(
        masterEnabled: true,
        startMinuteOfDay: 540,
        endMinuteOfDay: 1200,
        remindersPerDay: 9,
        weekdays: const <int>[1, 3],
        allowInvalid: true,
      );
      final rejected = await controller.saveSettings(oversized);
      expect(
        rejected,
        isA<WorkoutReminderFailure<WorkoutReminderState>>()
            .having(
              (f) => f.kind,
              'kind',
              WorkoutReminderFailureKind.invalidSettings,
            )
            .having(
              (f) => f.validationErrors,
              'validationErrors',
              const <WorkoutSettingsValidationError>[
                WorkoutSettingsValidationError.invalidRemindersPerDay,
              ],
            ),
      );
      expect(reminderRepo.saveSettingsCalls, 0);

      // Count equal to effective capacity (6 in 09:00-16:30) is accepted and saved.
      final exactCapacity = WorkoutReminderSettings(
        masterEnabled: false,
        startMinuteOfDay: 540,
        endMinuteOfDay: 990,
        remindersPerDay: 6,
        weekdays: const <int>[1, 3],
      );
      final accepted = await controller.saveSettings(exactCapacity);
      expect(accepted, isA<WorkoutReminderSuccess<WorkoutReminderState>>());
      expect(reminderRepo.saveSettingsCalls, 1);
      expect(controller.settings.remindersPerDay, 6);

      // Master-enabled and weekday-only updates continue working on normalized settings.
      final masterResult = await controller.setMasterEnabled(true);
      expect(masterResult, isA<WorkoutReminderSuccess<WorkoutReminderState>>());
      expect(controller.settings.masterEnabled, isTrue);
      expect(controller.settings.remindersPerDay, 6);

      controller.bindTrackingPreferencesController(trackingController);
      await controller.waitForPendingOperations();
      expect(controller.settings.weekdays, {2, 4});
      expect(controller.settings.remindersPerDay, 6);
    });

    test('permission refresh, explicit requestPermission reconciliation, openNotificationSettings, and resume rollover work reliably', () async {
      var now = DateTime(2026, 12, 30, 10, 0);
      final reminderRepo =
          FakeWorkoutReminderRepository(
              now: () => now,
              permission: const WorkoutNotificationPermissionSnapshot(
                status: WorkoutReminderPermissionStatus.denied,
                notificationsEnabled: true,
                channelEnabled: true,
                runtimePermissionGranted: false,
                canShowNotification: false,
                hasRequestedPermission: false,
              ),
            )
            ..preservedSettingsByOwner[_ownerA] = WorkoutReminderSettings(
              masterEnabled: true,
              weekdays: const <int>[3, 4],
            );
      final workoutRepo = _FakeWorkoutHistoryRepository();
      final controller = WorkoutReminderController(
        repository: reminderRepo,
        workoutHistoryRepository: workoutRepo,
        now: () => now,
      );
      addTearDown(controller.dispose);

      await controller.syncOwner(_ownerA);
      expect(reminderRepo.requestPermissionCalls, 0);
      expect(controller.permission.canShowNotification, isFalse);

      await controller.refreshPermission();
      expect(reminderRepo.getPermissionCalls, 1);

      reminderRepo.permissionAfterRequest =
          const WorkoutNotificationPermissionSnapshot(
            status: WorkoutReminderPermissionStatus.granted,
            notificationsEnabled: true,
            channelEnabled: true,
            runtimePermissionGranted: true,
            canShowNotification: true,
            hasRequestedPermission: true,
          );
      final reqResult = await controller.requestPermission();
      expect(
        reqResult,
        isA<WorkoutReminderSuccess<WorkoutNotificationPermissionSnapshot>>(),
      );
      expect(reminderRepo.requestPermissionCalls, 1);
      expect(controller.permission.canShowNotification, isTrue);
      // Reconciles active native schedule after permission is granted.
      expect(reminderRepo.activateOwnerCalls, 2);

      final opened = await controller.openNotificationSettings();
      expect(opened, isA<WorkoutReminderSuccess<bool>>());
      expect(reminderRepo.openNotificationSettingsCalls, 1);

      // Resume on new local day refreshes and syncs new date completion snapshot.
      now = DateTime(2026, 12, 31, 9, 0);
      await controller.handleAppResumed();
      expect(controller.syncedCompletionDateKey, '2026-12-31');
    });

    test('buffers cold/warm workout destinations with owner gating and clears on sign-out', () async {
      final authRepo = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
        initialUserId: _ownerA,
      );
      final authController = AuthSessionController(authRepo);
      final reminderRepo = FakeWorkoutReminderRepository()
        ..pendingDestination = const WorkoutNotificationDestination(
          destination: 'workouts',
        );
      final controller = WorkoutReminderController(
        repository: reminderRepo,
        now: () => DateTime(2026, 12, 30, 10, 0),
      );
      addTearDown(() {
        controller.dispose();
        authController.dispose();
      });

      controller.bindAuthController(authController);
      await controller.startDestinationListening();

      // Cold-start tap is buffered while auth is still initializing.
      expect(
        controller.pendingDestination,
        const WorkoutNotificationDestination(destination: 'workouts'),
      );
      expect(
        controller.takePendingDestinationIfReady(expectedOwnerUserId: _ownerA),
        isNull,
      );

      await authController.start();
      await controller.waitForPendingOperations();

      // Mismatched owner cannot consume destination.
      expect(
        controller.takePendingDestinationIfReady(expectedOwnerUserId: _ownerB),
        isNull,
      );
      expect(
        controller.takePendingDestinationIfReady(expectedOwnerUserId: _ownerA),
        const WorkoutNotificationDestination(destination: 'workouts'),
      );
      // Consumed once.
      expect(
        controller.takePendingDestinationIfReady(expectedOwnerUserId: _ownerA),
        isNull,
      );

      // Warm-start emission buffers and clears on sign-out.
      reminderRepo.emitWarmDestination(
        const WorkoutNotificationDestination(destination: 'workouts'),
      );
      expect(
        controller.pendingDestination,
        const WorkoutNotificationDestination(destination: 'workouts'),
      );
      authRepo.emitSession(AuthSessionStatus.unauthenticated);
      await Future<void>.delayed(Duration.zero);
      await controller.waitForPendingOperations();
      expect(controller.pendingDestination, isNull);
    });

    testWidgets(
      'WorkoutReminderScope exposes helpers and safely triggers or no-ops syncCompletionIfPresent',
      (tester) async {
        final now = DateTime(2026, 12, 30, 10, 0);
        final reminderRepo = FakeWorkoutReminderRepository(now: () => now)
          ..preservedSettingsByOwner[_ownerA] = WorkoutReminderSettings(
            masterEnabled: true,
            weekdays: const <int>[3],
          );
        final workoutRepo = _FakeWorkoutHistoryRepository()
          ..sessions.add(
            _completedWorkout(
              id: '323e4567-e89b-42d3-a456-426614174099',
              ownerId: _ownerA,
              completedAtLocal: DateTime(2026, 12, 30, 9, 0),
            ),
          );
        final controller = WorkoutReminderController(
          repository: reminderRepo,
          workoutHistoryRepository: workoutRepo,
          now: () => now,
        );
        addTearDown(controller.dispose);
        await controller.syncOwner(_ownerA, syncScheduleAndCompletion: false);

        late BuildContext scopedContext;
        late BuildContext unscopedContext;

        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) {
                unscopedContext = context;
                return WorkoutReminderScope(
                  controller: controller,
                  child: Builder(
                    builder: (innerContext) {
                      scopedContext = innerContext;
                      return const SizedBox.shrink();
                    },
                  ),
                );
              },
            ),
          ),
        );

        // Safe no-op outside scope.
        expect(WorkoutReminderScope.maybeOf(unscopedContext), isNull);
        expect(
          await WorkoutReminderScope.syncCompletionIfPresent(unscopedContext),
          isNull,
        );

        // Scoped lookup and helper call sync today's completion snapshot.
        expect(WorkoutReminderScope.of(scopedContext), same(controller));
        expect(
          WorkoutReminderScope.settingsOf(scopedContext),
          controller.settings,
        );
        expect(
          WorkoutReminderScope.permissionOf(scopedContext),
          controller.permission,
        );
        expect(
          WorkoutReminderScope.stateOf(scopedContext),
          controller.reminderState,
        );

        final result = await WorkoutReminderScope.syncCompletionIfPresent(
          scopedContext,
        );
        expect(result, isA<WorkoutReminderSuccess<WorkoutReminderState>>());
        expect(controller.isCompletedToday, isTrue);
      },
    );
  });
}
