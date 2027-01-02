import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/cardio/domain/cardio_activity.dart';
import 'package:fittrack/features/cardio/domain/cardio_activity_repository.dart';
import 'package:fittrack/features/cardio/presentation/cardio_activity_details_page.dart';
import 'package:fittrack/features/cardio/presentation/cardio_activity_form_page.dart';
import 'package:fittrack/features/workout_reminders/domain/workout_reminder_settings.dart';
import 'package:fittrack/features/workout_reminders/presentation/workout_reminder_controller.dart';
import 'package:fittrack/features/workout_reminders/presentation/workout_reminder_scope.dart';
import 'package:fittrack/features/workouts/data/exercise_repository.dart';
import 'package:fittrack/features/workouts/domain/workout_models.dart';
import 'package:fittrack/features/workouts/domain/workout_repositories.dart';
import 'package:fittrack/features/workouts/presentation/active_workout_page.dart';
import 'package:fittrack/features/workouts/presentation/workout_logging_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../cardio/support/fake_cardio_activity_repository.dart';
import '../support/fake_workout_reminder_repository.dart';

const _owner = cardioTestOwner;
const _sessionId = '123e4567-e89b-42d3-a456-426614174201';
const _templateId = '123e4567-e89b-42d3-a456-426614174202';
const _templateExerciseId = '123e4567-e89b-42d3-a456-426614174203';
const _exerciseRowId = '123e4567-e89b-42d3-a456-426614174204';
const _remainingSessionId = '123e4567-e89b-42d3-a456-426614174205';

class _FakeWorkoutRepo
    implements
        WorkoutSessionRepository,
        WorkoutHistoryRepository,
        WorkoutSetRepository {
  _FakeWorkoutRepo({
    List<WorkoutSession> initialHistory = const <WorkoutSession>[],
    this.activeSessionValue,
    this.activeExercises = const <WorkoutSessionExercise>[],
    DateTime Function()? clock,
  }) : historySessions = List<WorkoutSession>.of(initialHistory),
       clock = clock ?? DateTime.now;

  final List<WorkoutSession> historySessions;
  final Map<String, List<WorkoutSet>> setsByExercise =
      <String, List<WorkoutSet>>{};
  final DateTime Function() clock;
  WorkoutSession? activeSessionValue;
  List<WorkoutSessionExercise> activeExercises;

  WorkoutFailureKind? completeFailure;
  WorkoutFailureKind? abandonFailure;
  WorkoutFailureKind? logManualFailure;
  WorkoutFailureKind? logTemplateFailure;
  WorkoutFailureKind? deleteFailure;
  WorkoutFailureKind? historyFailure;

  int _sequence = 10;

  @override
  Future<WorkoutResult<WorkoutSession>> completeSession(
    String id, {
    int? recordedDurationSeconds,
    WorkoutDurationSource durationSource = WorkoutDurationSource.none,
  }) async {
    if (completeFailure case final failure?) {
      return WorkoutFailure<WorkoutSession>(failure);
    }
    final current = activeSessionValue!;
    final completed = WorkoutSession(
      id: current.id,
      ownerId: current.ownerId,
      sourceTemplateId: current.sourceTemplateId,
      name: current.name,
      startedAt: current.startedAt,
      completedAt: clock().toUtc(),
      recordedDurationSeconds: recordedDurationSeconds,
      durationSource: durationSource,
      isManualLog: current.isManualLog,
      status: WorkoutSessionStatus.completed,
      notes: current.notes,
    );
    activeSessionValue = completed;
    historySessions.add(completed);
    return WorkoutSuccess<WorkoutSession>(completed);
  }

  @override
  Future<WorkoutResult<WorkoutSession>> abandonSession(String id) async {
    if (abandonFailure case final failure?) {
      return WorkoutFailure<WorkoutSession>(failure);
    }
    final current = activeSessionValue!;
    final abandoned = WorkoutSession(
      id: current.id,
      ownerId: current.ownerId,
      sourceTemplateId: current.sourceTemplateId,
      name: current.name,
      startedAt: current.startedAt,
      abandonedAt: clock().toUtc(),
      isManualLog: current.isManualLog,
      status: WorkoutSessionStatus.abandoned,
      notes: current.notes,
    );
    activeSessionValue = abandoned;
    return WorkoutSuccess<WorkoutSession>(abandoned);
  }

  @override
  Future<WorkoutResult<WorkoutSession>> logManualExercise(
    WorkoutManualExerciseDraft draft,
  ) async {
    if (logManualFailure case final failure?) {
      return WorkoutFailure<WorkoutSession>(failure);
    }
    final now = clock().toUtc();
    final session = WorkoutSession(
      id: '123e4567-e89b-42d3-a456-4266141743${_sequence++}',
      ownerId: _owner,
      name: draft.exerciseName,
      startedAt: now,
      completedAt: now,
      recordedDurationSeconds: draft.recordedDurationSeconds,
      durationSource: draft.durationSource,
      isManualLog: true,
      status: WorkoutSessionStatus.completed,
    );
    historySessions.add(session);
    return WorkoutSuccess<WorkoutSession>(session);
  }

  @override
  Future<WorkoutResult<WorkoutSession>> logManualTemplate(
    WorkoutManualTemplateDraft draft,
  ) async {
    if (logTemplateFailure case final failure?) {
      return WorkoutFailure<WorkoutSession>(failure);
    }
    final now = clock().toUtc();
    final session = WorkoutSession(
      id: '123e4567-e89b-42d3-a456-4266141743${_sequence++}',
      ownerId: _owner,
      sourceTemplateId: draft.templateId,
      name: 'Template Workout',
      startedAt: now,
      completedAt: now,
      recordedDurationSeconds: draft.recordedDurationSeconds,
      durationSource: draft.durationSource,
      isManualLog: true,
      status: WorkoutSessionStatus.completed,
    );
    historySessions.add(session);
    return WorkoutSuccess<WorkoutSession>(session);
  }

  @override
  Future<WorkoutResult<void>> deleteManualExercise(String sessionId) async {
    if (deleteFailure case final failure?) {
      return WorkoutFailure<void>(failure);
    }
    historySessions.removeWhere((session) => session.id == sessionId);
    return const WorkoutSuccess<void>(null);
  }

  @override
  Future<WorkoutResult<List<WorkoutSession>>> history({
    WorkoutSessionStatus? status,
    DateTime? from,
    DateTime? through,
    WorkoutSession? before,
    int limit = 20,
  }) async {
    if (historyFailure case final failure?) {
      return WorkoutFailure<List<WorkoutSession>>(failure);
    }
    final filtered = historySessions.where((session) {
      if (status != null && session.status != status) return false;
      final stamp = session.startedAt;
      if (from != null && stamp.isBefore(from)) return false;
      if (through != null && stamp.isAfter(through)) return false;
      return true;
    }).toList();
    return WorkoutSuccess<List<WorkoutSession>>(filtered.take(limit).toList());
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

  @override
  Future<WorkoutResult<List<WorkoutSessionExercise>>> sessionExercises(
    String sessionId,
  ) async => WorkoutSuccess<List<WorkoutSessionExercise>>(activeExercises);

  @override
  Future<WorkoutResult<List<WorkoutSet>>> listSets(
    String sessionExerciseId,
  ) async => WorkoutSuccess<List<WorkoutSet>>(
    setsByExercise[sessionExerciseId] ?? const <WorkoutSet>[],
  );

  @override
  Future<WorkoutResult<WorkoutSession?>> activeSession() async =>
      WorkoutSuccess<WorkoutSession?>(activeSessionValue);

  @override
  Future<WorkoutResult<WorkoutSession?>> getSession(String id) async =>
      WorkoutSuccess<WorkoutSession?>(
        activeSessionValue?.id == id ? activeSessionValue : null,
      );

  @override
  Future<WorkoutResult<WorkoutSession>> startSession({
    String? templateId,
    String? name,
  }) => throw UnimplementedError();

  @override
  Future<WorkoutResult<WorkoutSession>> updateSession(
    String id, {
    required String name,
    required String? notes,
  }) => throw UnimplementedError();

  @override
  Future<WorkoutResult<WorkoutSessionExercise>> addExercise(
    String sessionId,
    WorkoutSessionExerciseDraft draft,
  ) => throw UnimplementedError();

  @override
  Future<WorkoutResult<void>> removeExercise(
    String sessionId,
    String sessionExerciseId,
  ) => throw UnimplementedError();

  @override
  Future<WorkoutResult<List<WorkoutSessionExercise>>> reorderExercises(
    String sessionId,
    List<String> sessionExerciseIds,
  ) => throw UnimplementedError();

  @override
  Future<WorkoutResult<WorkoutSet>> saveSet(
    String sessionExerciseId,
    WorkoutSetDraft draft,
  ) => throw UnimplementedError();

  @override
  Future<WorkoutResult<void>> deleteSet(String id) =>
      throw UnimplementedError();
}

Widget _wrapScopedApp({
  required WidgetTester tester,
  required Key appKey,
  required WorkoutReminderController controller,
  required Widget child,
}) {
  tester.view.physicalSize = const Size(800, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  return FitTrackMotionScope(
    config: const FitTrackMotionConfig(reducedMotion: true),
    child: WorkoutReminderScope(
      controller: controller,
      child: MaterialApp(key: appKey, theme: AppTheme.light, home: child),
    ),
  );
}

Future<void> _pushScopedPage(
  WidgetTester tester, {
  required String scenarioKey,
  required WorkoutReminderController controller,
  required Widget page,
}) async {
  await tester.pumpWidget(
    _wrapScopedApp(
      tester: tester,
      appKey: ValueKey<String>(scenarioKey),
      controller: controller,
      child: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            key: Key('open_$scenarioKey'),
            onPressed: () =>
                Navigator.of(context)
                    .push<void>(MaterialPageRoute<void>(builder: (_) => page)),
            child: const Text('Open'),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(Key('open_$scenarioKey')));
  await tester.pumpAndSettle();
}

Future<void> _scrollActiveAndTap(WidgetTester tester, Finder target) async {
  final scrollable = find
      .descendant(
        of: find.byType(ListView),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Scrollable &&
              widget.axisDirection == AxisDirection.down,
        ),
      )
      .first;
  if (target.evaluate().isEmpty) {
    final position = tester.state<ScrollableState>(scrollable).position;
    position.jumpTo(position.minScrollExtent);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(target, 200, scrollable: scrollable);
    await tester.pumpAndSettle();
  }
  expect(target, findsOneWidget);
  await Scrollable.ensureVisible(tester.element(target), alignment: 0.5);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<WorkoutReminderController> _createController({
  required DateTime Function() now,
  required FakeWorkoutReminderRepository reminderRepo,
  WorkoutHistoryRepository? workoutHistoryRepo,
  CardioActivityRepository? cardioRepo,
}) async {
  reminderRepo.preservedSettingsByOwner[_owner] = WorkoutReminderSettings(
    masterEnabled: true,
    weekdays: const <int>[1, 2, 3, 4, 5, 6, 7],
  );
  final controller = WorkoutReminderController(
    repository: reminderRepo,
    workoutHistoryRepository: workoutHistoryRepo,
    cardioRepository: cardioRepo,
    now: now,
  );
  await controller.syncOwner(_owner);
  return controller;
}

void main() {
  group('Workout & cardio completion sync across mutation flows', () {
    testWidgets(
      'ActiveWorkoutPage syncs completion only on completed session started today, never on abandon, failure, or yesterday startedAt',
      (tester) async {
        final now = DateTime(2026, 12, 30, 12, 0);
        const exercisesRepo = LocalExerciseRepository();
        final bench = exercisesRepo.getAllBuiltInExercises().first;

        // 1. Completing session started today marks today completed.
        final todayReminderRepo = FakeWorkoutReminderRepository(now: () => now);
        final todaySession = WorkoutSession(
          id: _sessionId,
          ownerId: _owner,
          name: 'Today Push',
          startedAt: DateTime(2026, 12, 30, 11, 0),
          status: WorkoutSessionStatus.unfinished,
        );
        final todayWorkoutRepo = _FakeWorkoutRepo(
          activeSessionValue: todaySession,
          activeExercises: <WorkoutSessionExercise>[
            WorkoutSessionExercise(
              id: _exerciseRowId,
              sessionId: _sessionId,
              exercise: WorkoutExerciseReference(
                exerciseId: bench.id,
                isCustom: false,
              ),
              order: 1,
              plannedSets: 3,
              targetRepetitions: 8,
              targetWeightKg: 20,
            ),
          ],
          clock: () => now,
        );
        final todayController = await _createController(
          now: () => now,
          reminderRepo: todayReminderRepo,
          workoutHistoryRepo: todayWorkoutRepo,
        );
        addTearDown(todayController.dispose);
        expect(todayController.isCompletedToday, isFalse);

        await tester.pumpWidget(
          _wrapScopedApp(
            tester: tester,
            appKey: const ValueKey<String>('active_today'),
            controller: todayController,
            child: ActiveWorkoutPage(
              session: todaySession,
              sessionRepository: todayWorkoutRepo,
              setRepository: todayWorkoutRepo,
              exerciseRepository: exercisesRepo,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await _scrollActiveAndTap(
          tester,
          find.byKey(const Key('complete_workout')),
        );
        await tester.tap(find.widgetWithText(FilledButton, 'Complete'));
        await tester.pumpAndSettle();
        await todayController.waitForPendingOperations();

        expect(todayController.isCompletedToday, isTrue);
        expect(todayController.hasPendingAlarm, isFalse);

        // 2. Completing overnight session started yesterday does NOT mark today completed.
        final overnightReminderRepo = FakeWorkoutReminderRepository(
          now: () => now,
        );
        final overnightSession = WorkoutSession(
          id: _sessionId,
          ownerId: _owner,
          name: 'Midnight Lift',
          startedAt: DateTime(2026, 12, 29, 23, 50),
          status: WorkoutSessionStatus.unfinished,
        );
        final overnightWorkoutRepo = _FakeWorkoutRepo(
          activeSessionValue: overnightSession,
          clock: () => now,
        );
        final overnightController = await _createController(
          now: () => now,
          reminderRepo: overnightReminderRepo,
          workoutHistoryRepo: overnightWorkoutRepo,
        );
        addTearDown(overnightController.dispose);

        await tester.pumpWidget(
          _wrapScopedApp(
            tester: tester,
            appKey: const ValueKey<String>('active_overnight'),
            controller: overnightController,
            child: ActiveWorkoutPage(
              session: overnightSession,
              sessionRepository: overnightWorkoutRepo,
              setRepository: overnightWorkoutRepo,
              exerciseRepository: exercisesRepo,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await _scrollActiveAndTap(
          tester,
          find.byKey(const Key('complete_workout')),
        );
        await tester.tap(find.widgetWithText(FilledButton, 'Complete'));
        await tester.pumpAndSettle();
        await overnightController.waitForPendingOperations();

        expect(overnightController.isCompletedToday, isFalse);

        // 3. Failed completeSession and abandonSession do not mark today completed.
        final abandonReminderRepo = FakeWorkoutReminderRepository(
          now: () => now,
        );
        final activeSession = WorkoutSession(
          id: _sessionId,
          ownerId: _owner,
          name: 'Failed / Abandoned Lift',
          startedAt: DateTime(2026, 12, 30, 11, 15),
          status: WorkoutSessionStatus.unfinished,
        );
        final failAndAbandonRepo = _FakeWorkoutRepo(
          activeSessionValue: activeSession,
          clock: () => now,
        )..completeFailure = WorkoutFailureKind.unavailable;
        final failController = await _createController(
          now: () => now,
          reminderRepo: abandonReminderRepo,
          workoutHistoryRepo: failAndAbandonRepo,
        );
        addTearDown(failController.dispose);
        final syncsBeforeFailure =
            abandonReminderRepo.syncCompletionSnapshotCalls;

        await tester.pumpWidget(
          _wrapScopedApp(
            tester: tester,
            appKey: const ValueKey<String>('active_fail_abandon'),
            controller: failController,
            child: ActiveWorkoutPage(
              session: activeSession,
              sessionRepository: failAndAbandonRepo,
              setRepository: failAndAbandonRepo,
              exerciseRepository: exercisesRepo,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await _scrollActiveAndTap(
          tester,
          find.byKey(const Key('complete_workout')),
        );
        await tester.tap(find.widgetWithText(FilledButton, 'Complete'));
        await tester.pumpAndSettle();
        await failController.waitForPendingOperations();

        expect(failController.isCompletedToday, isFalse);
        expect(
          abandonReminderRepo.syncCompletionSnapshotCalls,
          syncsBeforeFailure,
        );

        await _scrollActiveAndTap(
          tester,
          find.byKey(const Key('abandon_workout')),
        );
        await tester.tap(find.widgetWithText(FilledButton, 'Abandon'));
        await tester.pumpAndSettle();
        await failController.waitForPendingOperations();

        expect(failController.isCompletedToday, isFalse);
        expect(
          abandonReminderRepo.syncCompletionSnapshotCalls,
          syncsBeforeFailure,
        );
      },
    );

    testWidgets(
      'WorkoutLoggingPage syncs manual strength save, inline cardio save, template save, and deletion with fallback safety',
      (tester) async {
        const exercisesRepo = LocalExerciseRepository();
        final bench = exercisesRepo.getAllBuiltInExercises().firstWhere(
          (exercise) => exercise.name == 'Barbell Bench Press',
        );

        // 1. Manual strength save (failure stays false -> retry succeeds -> true).
        final manualReminderRepo = FakeWorkoutReminderRepository(
          now: DateTime.now,
        );
        final manualWorkoutRepo = _FakeWorkoutRepo()
          ..logManualFailure = WorkoutFailureKind.unavailable;
        final manualCardioRepo = FakeCardioActivityRepository(ownerId: _owner);
        final manualController = await _createController(
          now: DateTime.now,
          reminderRepo: manualReminderRepo,
          workoutHistoryRepo: manualWorkoutRepo,
          cardioRepo: manualCardioRepo,
        );
        addTearDown(manualController.dispose);

        await tester.pumpWidget(
          _wrapScopedApp(
            tester: tester,
            appKey: const ValueKey<String>('logging_manual_strength'),
            controller: manualController,
            child: Scaffold(
              body: WorkoutLoggingPage(
                exercises: exercisesRepo,
                sessions: manualWorkoutRepo,
                sets: manualWorkoutRepo,
                history: manualWorkoutRepo,
                cardio: manualCardioRepo,
                dashboard: null,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final bodyPart = find.byKey(const Key('manual_body_part'));
        await tester.ensureVisible(bodyPart);
        await tester.pumpAndSettle();
        await tester.tap(bodyPart);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Chest').last);
        await tester.pumpAndSettle();

        final exerciseDropdown = find.byKey(const Key('manual_exercise'));
        await tester.ensureVisible(exerciseDropdown);
        await tester.pumpAndSettle();
        await tester.tap(exerciseDropdown);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Barbell Bench Press').last);
        await tester.pumpAndSettle();

        await tester.enterText(find.byKey(const Key('manual_set_reps_0')), '8');
        await tester.enterText(
          find.byKey(const Key('manual_set_weight_0')),
          '40',
        );

        final saveManual = find.byKey(const Key('save_manual_workout'));
        await tester.ensureVisible(saveManual);
        await tester.pumpAndSettle();
        await tester.tap(saveManual);
        await tester.pumpAndSettle();
        await manualController.waitForPendingOperations();
        expect(manualController.isCompletedToday, isFalse);

        manualWorkoutRepo.logManualFailure = null;
        await tester.ensureVisible(saveManual);
        await tester.pumpAndSettle();
        await tester.tap(saveManual);
        await tester.pumpAndSettle();
        await manualController.waitForPendingOperations();
        expect(manualController.isCompletedToday, isTrue);

        // 2. Inline cardio save marks today completed.
        final cardioReminderRepo = FakeWorkoutReminderRepository(
          now: DateTime.now,
        );
        final cardioWorkoutRepo = _FakeWorkoutRepo();
        final inlineCardioRepo = FakeCardioActivityRepository(ownerId: _owner);
        final inlineCardioController = await _createController(
          now: DateTime.now,
          reminderRepo: cardioReminderRepo,
          workoutHistoryRepo: cardioWorkoutRepo,
          cardioRepo: inlineCardioRepo,
        );
        addTearDown(inlineCardioController.dispose);

        await tester.pumpWidget(
          _wrapScopedApp(
            tester: tester,
            appKey: const ValueKey<String>('logging_inline_cardio'),
            controller: inlineCardioController,
            child: Scaffold(
              body: WorkoutLoggingPage(
                exercises: exercisesRepo,
                sessions: cardioWorkoutRepo,
                sets: cardioWorkoutRepo,
                history: cardioWorkoutRepo,
                cardio: inlineCardioRepo,
                dashboard: null,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final cardioSegment = find.descendant(
          of: find.byKey(const Key('workout_log_mode_toggle')),
          matching: find.text('Cardio'),
        );
        await tester.ensureVisible(cardioSegment);
        await tester.pumpAndSettle();
        await tester.tap(cardioSegment);
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('inline_cardio_duration_minutes')),
          '20',
        );
        final saveInlineCardio = find.byKey(const Key('save_inline_cardio'));
        await tester.ensureVisible(saveInlineCardio);
        await tester.pumpAndSettle();
        await tester.tap(saveInlineCardio);
        await tester.pumpAndSettle();
        await inlineCardioController.waitForPendingOperations();

        expect(inlineCardioRepo.createCalls, 1);
        expect(inlineCardioController.isCompletedToday, isTrue);

        // 3. Template workout save marks today completed.
        final templateReminderRepo = FakeWorkoutReminderRepository(
          now: DateTime.now,
        );
        final templateWorkoutRepo = _FakeWorkoutRepo();
        final templateCardioRepo = FakeCardioActivityRepository(
          ownerId: _owner,
        );
        final templateController = await _createController(
          now: DateTime.now,
          reminderRepo: templateReminderRepo,
          workoutHistoryRepo: templateWorkoutRepo,
          cardioRepo: templateCardioRepo,
        );
        addTearDown(templateController.dispose);

        final createdAt = DateTime.now().toUtc();
        final template = WorkoutTemplate(
          id: _templateId,
          ownerId: _owner,
          name: 'Quick Chest',
          exercises: <WorkoutTemplateExercise>[
            WorkoutTemplateExercise(
              id: _templateExerciseId,
              templateId: _templateId,
              exercise: WorkoutExerciseReference(
                exerciseId: bench.id,
                isCustom: false,
              ),
              order: 1,
              plannedSets: 1,
              targetRepetitions: 8,
              targetLoadType: WorkoutLoadType.mass,
              targetLoadValue: 40,
              targetLoadUnit: WorkoutLoadUnit.kg,
              targetLoadBasis: WorkoutLoadBasis.total,
            ),
          ],
          createdAt: createdAt,
          updatedAt: createdAt,
        );

        await tester.pumpWidget(
          _wrapScopedApp(
            tester: tester,
            appKey: const ValueKey<String>('logging_template'),
            controller: templateController,
            child: Scaffold(
              body: WorkoutLoggingPage(
                exercises: exercisesRepo,
                sessions: templateWorkoutRepo,
                sets: templateWorkoutRepo,
                history: templateWorkoutRepo,
                cardio: templateCardioRepo,
                dashboard: null,
                template: template,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final addActualSet = find.byKey(const Key('template_add_actual_set_0'));
        await tester.ensureVisible(addActualSet);
        await tester.pumpAndSettle();
        await tester.tap(addActualSet);
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('template_set_reps_0_0')),
          '8',
        );
        await tester.enterText(
          find.byKey(const Key('template_set_weight_0_0')),
          '40',
        );
        final saveTemplate = find.byKey(const Key('save_template_workout'));
        await tester.ensureVisible(saveTemplate);
        await tester.pumpAndSettle();
        await tester.tap(saveTemplate);
        await tester.pumpAndSettle();
        await templateController.waitForPendingOperations();

        expect(templateController.isCompletedToday, isTrue);

        // 4. Manual strength log delete re-evaluates accurately:
        //    - preserves true when another completed session remains today
        //    - clears to false when last activity today is deleted
        //    - preserves prior state without fabricating false when history read fails
        final nowUtc = DateTime.now().toUtc();
        final deletableA = WorkoutSession(
          id: '123e4567-e89b-42d3-a456-426614174501',
          ownerId: _owner,
          name: 'Barbell Bench Press',
          startedAt: nowUtc,
          completedAt: nowUtc,
          isManualLog: true,
          status: WorkoutSessionStatus.completed,
        );
        final deletableB = WorkoutSession(
          id: _remainingSessionId,
          ownerId: _owner,
          name: 'Barbell Curl',
          startedAt: nowUtc.subtract(const Duration(minutes: 10)),
          completedAt: nowUtc.subtract(const Duration(minutes: 10)),
          isManualLog: true,
          status: WorkoutSessionStatus.completed,
        );
        final deleteReminderRepo = FakeWorkoutReminderRepository(
          now: DateTime.now,
        );
        final deleteWorkoutRepo = _FakeWorkoutRepo(
          initialHistory: <WorkoutSession>[deletableA, deletableB],
        );
        final deleteCardioRepo = FakeCardioActivityRepository(ownerId: _owner);
        final deleteController = await _createController(
          now: DateTime.now,
          reminderRepo: deleteReminderRepo,
          workoutHistoryRepo: deleteWorkoutRepo,
          cardioRepo: deleteCardioRepo,
        );
        addTearDown(deleteController.dispose);
        expect(deleteController.isCompletedToday, isTrue);

        await tester.pumpWidget(
          _wrapScopedApp(
            tester: tester,
            appKey: const ValueKey<String>('logging_delete_ok'),
            controller: deleteController,
            child: Scaffold(
              body: WorkoutLoggingPage(
                exercises: exercisesRepo,
                sessions: deleteWorkoutRepo,
                sets: deleteWorkoutRepo,
                history: deleteWorkoutRepo,
                cardio: deleteCardioRepo,
                dashboard: null,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final deleteAButton = find.byKey(
          const Key(
            'recent_strength_delete_123e4567-e89b-42d3-a456-426614174501',
          ),
        );
        await tester.ensureVisible(deleteAButton);
        await tester.pumpAndSettle();
        await tester.tap(deleteAButton);
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
        await tester.pumpAndSettle();
        await deleteController.waitForPendingOperations();

        expect(deleteWorkoutRepo.historySessions, hasLength(1));
        expect(deleteController.isCompletedToday, isTrue);

        final deleteBButton = find.byKey(
          const Key('recent_strength_delete_$_remainingSessionId'),
        );
        await tester.ensureVisible(deleteBButton);
        await tester.pumpAndSettle();
        await tester.tap(deleteBButton);
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
        await tester.pumpAndSettle();
        await deleteController.waitForPendingOperations();

        expect(deleteWorkoutRepo.historySessions, isEmpty);
        expect(deleteController.isCompletedToday, isFalse);

        final failCheckSession = WorkoutSession(
          id: '123e4567-e89b-42d3-a456-426614174509',
          ownerId: _owner,
          name: 'Barbell Bench Press',
          startedAt: nowUtc,
          completedAt: nowUtc,
          isManualLog: true,
          status: WorkoutSessionStatus.completed,
        );
        final failReadReminderRepo = FakeWorkoutReminderRepository(
          now: DateTime.now,
        );
        final failReadWorkoutRepo = _FakeWorkoutRepo(
          initialHistory: <WorkoutSession>[failCheckSession],
        );
        final failReadController = await _createController(
          now: DateTime.now,
          reminderRepo: failReadReminderRepo,
          workoutHistoryRepo: failReadWorkoutRepo,
          cardioRepo: FakeCardioActivityRepository(ownerId: _owner),
        );
        addTearDown(failReadController.dispose);
        expect(failReadController.isCompletedToday, isTrue);

        await tester.pumpWidget(
          _wrapScopedApp(
            tester: tester,
            appKey: const ValueKey<String>('logging_delete_read_fail'),
            controller: failReadController,
            child: Scaffold(
              body: WorkoutLoggingPage(
                exercises: exercisesRepo,
                sessions: failReadWorkoutRepo,
                sets: failReadWorkoutRepo,
                history: failReadWorkoutRepo,
                cardio: FakeCardioActivityRepository(ownerId: _owner),
                dashboard: null,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final deleteFailButton = find.byKey(
          const Key(
            'recent_strength_delete_123e4567-e89b-42d3-a456-426614174509',
          ),
        );
        await tester.ensureVisible(deleteFailButton);
        await tester.pumpAndSettle();
        await tester.tap(deleteFailButton);
        await tester.pumpAndSettle();
        failReadWorkoutRepo.historyFailure = WorkoutFailureKind.unavailable;
        final syncCountBeforeDelete =
            failReadReminderRepo.syncCompletionSnapshotCalls;
        await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
        await tester.pumpAndSettle();
        await failReadController.waitForPendingOperations();

        expect(
          failReadReminderRepo.syncCompletionSnapshotCalls,
          syncCountBeforeDelete,
        );
        expect(failReadController.isCompletedToday, isTrue);
      },
    );

    testWidgets(
      'CardioActivityFormPage and CardioActivityDetailsPage sync create, edit across dates, and delete accurately',
      (tester) async {
        final noonToday = DateTime(2026, 12, 30, 12, 0);
        final yesterdayMorning = DateTime(2026, 12, 29, 9, 30);

        // 1. Create today -> completed today = true.
        final createTodayReminder = FakeWorkoutReminderRepository(
          now: () => noonToday,
        );
        final createTodayCardio = FakeCardioActivityRepository(
          ownerId: _owner,
          clock: () => noonToday,
        );
        final createTodayController = await _createController(
          now: () => noonToday,
          reminderRepo: createTodayReminder,
          cardioRepo: createTodayCardio,
        );
        addTearDown(createTodayController.dispose);

        await _pushScopedPage(
          tester,
          scenarioKey: 'cardio_create_today',
          controller: createTodayController,
          page: CardioActivityFormPage(
            repository: createTodayCardio,
            clock: () => noonToday,
          ),
        );
        await tester.enterText(
          find.byKey(const Key('cardio_duration_minutes')),
          '25',
        );
        tester.testTextInput.hide();
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const Key('save_cardio_activity')),
        );
        await tester.tap(find.byKey(const Key('save_cardio_activity')));
        await tester.pumpAndSettle();
        await createTodayController.waitForPendingOperations();

        expect(createTodayCardio.createCalls, 1);
        expect(createTodayController.isCompletedToday, isTrue);

        // 2. Create yesterday -> today remains false.
        final createYestReminder = FakeWorkoutReminderRepository(
          now: () => noonToday,
        );
        final createYestCardio = FakeCardioActivityRepository(
          ownerId: _owner,
          clock: () => yesterdayMorning,
        );
        final createYestController = await _createController(
          now: () => noonToday,
          reminderRepo: createYestReminder,
          cardioRepo: createYestCardio,
        );
        addTearDown(createYestController.dispose);

        await _pushScopedPage(
          tester,
          scenarioKey: 'cardio_create_yesterday',
          controller: createYestController,
          page: CardioActivityFormPage(
            repository: createYestCardio,
            clock: () => yesterdayMorning,
          ),
        );
        await tester.enterText(
          find.byKey(const Key('cardio_duration_minutes')),
          '20',
        );
        tester.testTextInput.hide();
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const Key('save_cardio_activity')),
        );
        await tester.tap(find.byKey(const Key('save_cardio_activity')));
        await tester.pumpAndSettle();
        await createYestController.waitForPendingOperations();

        expect(createYestCardio.createCalls, 1);
        expect(createYestController.isCompletedToday, isFalse);

        // 3. Edit yesterday -> today moves activity into today -> completed today = true;
        //    then edit today -> yesterday moves activity out of today -> completed today = false.
        final editActivity = CardioActivity(
          id: '123e4567-e89b-42d3-a456-426614174701',
          ownerUserId: _owner,
          activityType: CardioActivityType.running,
          activityAt: yesterdayMorning.toUtc(),
          durationSeconds: 1800,
          createdAt: yesterdayMorning.toUtc(),
          updatedAt: yesterdayMorning.toUtc(),
        );
        final editReminder = FakeWorkoutReminderRepository(
          now: () => noonToday,
        );
        final editCardio = FakeCardioActivityRepository(
          ownerId: _owner,
          clock: () => noonToday,
          initial: <CardioActivity>[editActivity],
        );
        final editController = await _createController(
          now: () => noonToday,
          reminderRepo: editReminder,
          cardioRepo: editCardio,
        );
        addTearDown(editController.dispose);
        expect(editController.isCompletedToday, isFalse);

        await _pushScopedPage(
          tester,
          scenarioKey: 'cardio_edit_to_today',
          controller: editController,
          page: CardioActivityFormPage(
            repository: editCardio,
            activityId: editActivity.id,
            clock: () => noonToday,
          ),
        );
        await tester.ensureVisible(find.byKey(const Key('cardio_choose_date')));
        await tester.tap(find.byKey(const Key('cardio_choose_date')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(DatePickerDialog),
            matching: find.text('30'),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(DatePickerDialog),
            matching: find.text('OK'),
          ),
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.byKey(const Key('save_cardio_activity')),
        );
        await tester.tap(find.byKey(const Key('save_cardio_activity')));
        await tester.pumpAndSettle();
        await editController.waitForPendingOperations();

        expect(editCardio.updateCalls, 1);
        expect(editController.isCompletedToday, isTrue);

        // Move back to yesterday (29) -> completed today = false.
        await _pushScopedPage(
          tester,
          scenarioKey: 'cardio_edit_to_yesterday',
          controller: editController,
          page: CardioActivityFormPage(
            repository: editCardio,
            activityId: editActivity.id,
            clock: () => noonToday,
          ),
        );
        await tester.ensureVisible(find.byKey(const Key('cardio_choose_date')));
        await tester.tap(find.byKey(const Key('cardio_choose_date')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(DatePickerDialog),
            matching: find.text('29'),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(DatePickerDialog),
            matching: find.text('OK'),
          ),
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.byKey(const Key('save_cardio_activity')),
        );
        await tester.tap(find.byKey(const Key('save_cardio_activity')));
        await tester.pumpAndSettle();
        await editController.waitForPendingOperations();

        expect(editCardio.updateCalls, 2);
        expect(editController.isCompletedToday, isFalse);

        // 4. Delete today cardio via CardioActivityDetailsPage:
        //    - keeps true while a workout session remains today
        //    - becomes false when last cardio today is deleted
        final todayCardioA = CardioActivity(
          id: '123e4567-e89b-42d3-a456-426614174711',
          ownerUserId: _owner,
          activityType: CardioActivityType.outdoorCycling,
          activityAt: noonToday.toUtc(),
          durationSeconds: 1200,
          createdAt: noonToday.toUtc(),
          updatedAt: noonToday.toUtc(),
        );
        final remainingWorkout = WorkoutSession(
          id: _remainingSessionId,
          ownerId: _owner,
          name: 'Morning Squats',
          startedAt: noonToday.subtract(const Duration(hours: 1)).toUtc(),
          completedAt: noonToday.toUtc(),
          status: WorkoutSessionStatus.completed,
        );
        final deleteReminder = FakeWorkoutReminderRepository(
          now: () => noonToday,
        );
        final deleteCardioRepo = FakeCardioActivityRepository(
          ownerId: _owner,
          clock: () => noonToday,
          initial: <CardioActivity>[todayCardioA],
        );
        final deleteWorkoutRepo = _FakeWorkoutRepo(
          initialHistory: <WorkoutSession>[remainingWorkout],
          clock: () => noonToday,
        );
        final deleteController = await _createController(
          now: () => noonToday,
          reminderRepo: deleteReminder,
          workoutHistoryRepo: deleteWorkoutRepo,
          cardioRepo: deleteCardioRepo,
        );
        addTearDown(deleteController.dispose);
        expect(deleteController.isCompletedToday, isTrue);

        await _pushScopedPage(
          tester,
          scenarioKey: 'cardio_delete_with_remaining_workout',
          controller: deleteController,
          page: CardioActivityDetailsPage(
            repository: deleteCardioRepo,
            activityId: todayCardioA.id,
          ),
        );
        await tester.ensureVisible(
          find.byKey(const Key('delete_cardio_detail')),
        );
        await tester.tap(find.byKey(const Key('delete_cardio_detail')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('confirm_delete_cardio_detail')));
        await tester.pumpAndSettle();
        await deleteController.waitForPendingOperations();

        expect(deleteCardioRepo.deleteCalls, 1);
        expect(deleteController.isCompletedToday, isTrue);

        // Now remove remaining workout and delete a standalone today cardio -> false.
        deleteWorkoutRepo.historySessions.clear();
        final todayCardioB = CardioActivity(
          id: '123e4567-e89b-42d3-a456-426614174712',
          ownerUserId: _owner,
          activityType: CardioActivityType.walking,
          activityAt: noonToday.toUtc(),
          durationSeconds: 900,
          createdAt: noonToday.toUtc(),
          updatedAt: noonToday.toUtc(),
        );
        deleteCardioRepo.activities.add(todayCardioB);

        await _pushScopedPage(
          tester,
          scenarioKey: 'cardio_delete_last_activity',
          controller: deleteController,
          page: CardioActivityDetailsPage(
            repository: deleteCardioRepo,
            activityId: todayCardioB.id,
          ),
        );
        await tester.ensureVisible(
          find.byKey(const Key('delete_cardio_detail')),
        );
        await tester.tap(find.byKey(const Key('delete_cardio_detail')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('confirm_delete_cardio_detail')));
        await tester.pumpAndSettle();
        await deleteController.waitForPendingOperations();

        expect(deleteCardioRepo.deleteCalls, 2);
        expect(deleteController.isCompletedToday, isFalse);
      },
    );
  });
}
