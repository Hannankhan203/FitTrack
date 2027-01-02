import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/core/storage/owner_scoped_json_cache.dart';
import 'package:fittrack/features/workouts/data/exercise_repository.dart';
import 'package:fittrack/features/workouts/domain/exercise.dart';
import 'package:fittrack/features/workouts/domain/workout_models.dart';
import 'package:fittrack/features/workouts/presentation/active_rest_timer_controller.dart';

const _ownerA = '123e4567-e89b-42d3-a456-426614174000';
const _ownerB = '123e4567-e89b-42d3-a456-426614174001';
const _sessionA = '123e4567-e89b-42d3-a456-426614174100';
const _sessionB = '123e4567-e89b-42d3-a456-426614174101';
const _row1 = '123e4567-e89b-42d3-a456-426614174201';
const _row2 = '123e4567-e89b-42d3-a456-426614174202';

class _InMemoryKeyValueStore implements LocalJsonKeyValueStore {
  final Map<String, String> data = <String, String>{};

  @override
  Future<String?> readString(String key) async => data[key];

  @override
  Future<bool> writeString(String key, String value) async {
    data[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    data.remove(key);
    return true;
  }
}

WorkoutSessionExercise _sessionExercise({
  required String id,
  required String exerciseId,
  int? targetRestSeconds,
  bool isCustom = false,
}) => WorkoutSessionExercise(
  id: id,
  sessionId: _sessionA,
  exercise: WorkoutExerciseReference(
    exerciseId: exerciseId,
    isCustom: isCustom,
    ownerUserId: isCustom ? _ownerA : null,
  ),
  order: 1,
  plannedSets: 3,
  targetRestSeconds: targetRestSeconds,
);

void main() {
  const repository = LocalExerciseRepository();
  final benchPress = repository.getAllBuiltInExercises().firstWhere(
    (e) => e.id == 'barbell_bench_press',
  );
  final plank = repository.getAllBuiltInExercises().firstWhere(
    (e) => e.id == 'front_plank',
  );
  final running = repository.getAllBuiltInExercises().firstWhere(
    (e) => e.type == ExerciseType.cardio,
  );
  final customNoRest = Exercise(
    id: '223e4567-e89b-42d3-a456-426614174901',
    name: 'Custom Mobility Drill',
    categoryId: 'core',
    description: 'Custom exercise without default rest.',
    instructions: const [
      'Set a balanced posture and brace your core.',
      'Move smoothly with control through the full range.',
    ],
    primaryMuscles: const ['Core'],
    difficulty: ExerciseDifficulty.beginner,
    type: ExerciseType.bodyweight,
    source: ExerciseSource.custom,
    ownerUserId: _ownerA,
  );

  group('resolveRestDurationForSessionExercise', () {
    test('uses exercise defaultRestSeconds when no override is configured', () {
      final resolved = resolveRestDurationForSessionExercise(
        sessionExercise: _sessionExercise(
          id: _row1,
          exerciseId: benchPress.id,
        ),
        catalogExercise: benchPress,
      );
      expect(resolved, isNotNull);
      expect(resolved!.seconds, benchPress.defaultRestSeconds);
      expect(resolved.source, RestDurationSource.exerciseDefault);
    });

    test('gives template/session override precedence over exercise default', () {
      final resolved = resolveRestDurationForSessionExercise(
        sessionExercise: _sessionExercise(
          id: _row1,
          exerciseId: benchPress.id,
          targetRestSeconds: 180,
        ),
        catalogExercise: benchPress,
      );
      expect(resolved, isNotNull);
      expect(resolved!.seconds, 180);
      expect(resolved.source, RestDurationSource.templateOverride);
    });

    test('returns null for cardio exercises even if an override is present', () {
      final resolved = resolveRestDurationForSessionExercise(
        sessionExercise: _sessionExercise(
          id: _row1,
          exerciseId: running.id,
          targetRestSeconds: 90,
        ),
        catalogExercise: running,
      );
      expect(resolved, isNull);
    });

    test('returns null for non-cardio exercises with no default or override', () {
      final resolved = resolveRestDurationForSessionExercise(
        sessionExercise: _sessionExercise(
          id: _row1,
          exerciseId: customNoRest.id,
          isCustom: true,
        ),
        catalogExercise: customNoRest,
      );
      expect(resolved, isNull);
    });
  });

  group('ActiveRestTimerController', () {
    test(
      'starts automatically, stays accurate across background delay via wall clock, and completes',
      () {
        var clock = DateTime.utc(2027, 1, 1, 10, 0, 0);
        final controller = ActiveRestTimerController(
          ownerUserId: _ownerA,
          sessionId: _sessionA,
          nowUtc: () => clock,
        );
        addTearDown(controller.dispose);

        final started = controller.startForCompletedSet(
          sessionExercise: _sessionExercise(
            id: _row1,
            exerciseId: benchPress.id,
          ),
          catalogExercise: benchPress,
          exerciseName: benchPress.name,
          setEventKey: 'set-1:v1',
        );

        expect(started, isTrue);
        expect(controller.state.status, ActiveRestTimerStatus.running);
        expect(
          controller.state.configuredDurationSeconds,
          benchPress.defaultRestSeconds,
        );
        expect(
          controller.state.remainingSeconds,
          benchPress.defaultRestSeconds,
        );

        // Simulate app being backgrounded for 45 seconds without ticks.
        clock = clock.add(const Duration(seconds: 45));
        controller.reconcileNow();
        expect(controller.state.status, ActiveRestTimerStatus.running);
        expect(
          controller.state.remainingSeconds,
          benchPress.defaultRestSeconds! - 45,
        );

        // Simulate backgrounding past completion.
        clock = clock.add(Duration(seconds: benchPress.defaultRestSeconds!));
        controller.reconcileNow();
        expect(controller.state.status, ActiveRestTimerStatus.completed);
        expect(controller.state.remainingSeconds, 0);
        expect(controller.state.progress, 1.0);
      },
    );

    test(
      'supports pause, resume, temporary adjustment without mutating defaults, reset, and skip',
      () {
        var clock = DateTime.utc(2027, 1, 1, 10, 0, 0);
        final controller = ActiveRestTimerController(
          ownerUserId: _ownerA,
          sessionId: _sessionA,
          nowUtc: () => clock,
        );
        addTearDown(controller.dispose);

        final sessionExercise = _sessionExercise(
          id: _row1,
          exerciseId: benchPress.id,
          targetRestSeconds: 90,
        );
        controller.startForCompletedSet(
          sessionExercise: sessionExercise,
          catalogExercise: benchPress,
          exerciseName: benchPress.name,
          setEventKey: 'set-1:v1',
        );

        // Advance 10s, then pause (80s remaining).
        clock = clock.add(const Duration(seconds: 10));
        controller.pause();
        expect(controller.state.status, ActiveRestTimerStatus.paused);
        expect(controller.state.remainingSeconds, 80);

        // Time passing while paused must not reduce remaining time.
        clock = clock.add(const Duration(seconds: 30));
        controller.reconcileNow();
        expect(controller.state.remainingSeconds, 80);

        // Adjust +15s while paused -> 95s remaining, configured stays 90s.
        controller.adjustSeconds(15);
        expect(controller.state.remainingSeconds, 95);
        expect(controller.state.configuredDurationSeconds, 90);
        expect(controller.state.isTemporarilyAdjusted, isTrue);
        expect(sessionExercise.targetRestSeconds, 90);

        // Resume and advance 20s -> 75s remaining.
        controller.resume();
        expect(controller.state.status, ActiveRestTimerStatus.running);
        clock = clock.add(const Duration(seconds: 20));
        controller.reconcileNow();
        expect(controller.state.remainingSeconds, 75);

        // Adjust -15s while running -> 60s remaining.
        controller.adjustSeconds(-15);
        expect(controller.state.remainingSeconds, 60);
        expect(controller.state.configuredDurationSeconds, 90);

        // Reset restores original 90s and clears temporary flag.
        controller.reset();
        expect(controller.state.status, ActiveRestTimerStatus.running);
        expect(controller.state.remainingSeconds, 90);
        expect(controller.state.isTemporarilyAdjusted, isFalse);

        // Skip hides timer completely.
        controller.skip();
        expect(controller.state.status, ActiveRestTimerStatus.idle);
        expect(controller.state.isVisible, isFalse);
      },
    );

    test(
      'deduplicates identical completion events and replaces active countdown on next set',
      () {
        var clock = DateTime.utc(2027, 1, 1, 10, 0, 0);
        final controller = ActiveRestTimerController(
          ownerUserId: _ownerA,
          sessionId: _sessionA,
          nowUtc: () => clock,
        );
        addTearDown(controller.dispose);

        final firstStarted = controller.startForCompletedSet(
          sessionExercise: _sessionExercise(
            id: _row1,
            exerciseId: benchPress.id,
          ),
          catalogExercise: benchPress,
          exerciseName: benchPress.name,
          setEventKey: 'set-1:v1',
        );
        expect(firstStarted, isTrue);

        clock = clock.add(const Duration(seconds: 20));
        // Duplicate event key must not restart or replace remaining time.
        final duplicateStarted = controller.startForCompletedSet(
          sessionExercise: _sessionExercise(
            id: _row1,
            exerciseId: benchPress.id,
          ),
          catalogExercise: benchPress,
          exerciseName: benchPress.name,
          setEventKey: 'set-1:v1',
        );
        expect(duplicateStarted, isFalse);
        controller.reconcileNow();
        expect(
          controller.state.remainingSeconds,
          benchPress.defaultRestSeconds! - 20,
        );

        // Completing a different exercise's set replaces the single active countdown.
        final secondStarted = controller.startForCompletedSet(
          sessionExercise: _sessionExercise(
            id: _row2,
            exerciseId: plank.id,
          ),
          catalogExercise: plank,
          exerciseName: plank.name,
          setEventKey: 'set-2:v1',
        );
        expect(secondStarted, isTrue);
        expect(controller.state.sessionExerciseId, _row2);
        expect(controller.state.exerciseName, plank.name);
        expect(controller.state.remainingSeconds, plank.defaultRestSeconds);
      },
    );

    test('does not start for cardio or exercises without configured rest', () {
      final controller = ActiveRestTimerController(
        ownerUserId: _ownerA,
        sessionId: _sessionA,
      );
      addTearDown(controller.dispose);

      expect(
        controller.startForCompletedSet(
          sessionExercise: _sessionExercise(id: _row1, exerciseId: running.id),
          catalogExercise: running,
          exerciseName: running.name,
          setEventKey: 'cardio-1',
        ),
        isFalse,
      );
      expect(controller.state.isIdle, isTrue);

      expect(
        controller.startForCompletedSet(
          sessionExercise: _sessionExercise(
            id: _row2,
            exerciseId: customNoRest.id,
            isCustom: true,
          ),
          catalogExercise: customNoRest,
          exerciseName: customNoRest.name,
          setEventKey: 'custom-1',
        ),
        isFalse,
      );
      expect(controller.state.isIdle, isTrue);
    });

    test('clears when associated exercise is removed or session ends', () async {
      final kv = _InMemoryKeyValueStore();
      final store = LocalActiveRestTimerStore(store: kv);
      final controller = ActiveRestTimerController(
        ownerUserId: _ownerA,
        sessionId: _sessionA,
        store: store,
      );
      addTearDown(controller.dispose);

      controller.startForCompletedSet(
        sessionExercise: _sessionExercise(id: _row1, exerciseId: benchPress.id),
        catalogExercise: benchPress,
        exerciseName: benchPress.name,
        setEventKey: 'set-1',
      );
      expect(controller.state.isRunning, isTrue);

      // Removing a different exercise leaves the timer intact.
      controller.handleExerciseRemoved(_row2);
      expect(controller.state.isRunning, isTrue);

      // Removing the active timer's exercise clears it.
      controller.handleExerciseRemoved(_row1);
      expect(controller.state.isIdle, isTrue);

      // Restart and clear on session end.
      controller.startForCompletedSet(
        sessionExercise: _sessionExercise(id: _row1, exerciseId: benchPress.id),
        catalogExercise: benchPress,
        exerciseName: benchPress.name,
        setEventKey: 'set-2',
      );
      await controller.clearForSessionEnd();
      expect(controller.state.isIdle, isTrue);
      expect(kv.data, isEmpty);
    });

    test(
      'persists and restores strictly scoped to owner and session, failing closed on corrupt data',
      () async {
        var clock = DateTime.utc(2027, 1, 1, 10, 0, 0);
        final kv = _InMemoryKeyValueStore();
        final store = LocalActiveRestTimerStore(
          store: kv,
          nowUtc: () => clock,
        );

        final first = ActiveRestTimerController(
          ownerUserId: _ownerA,
          sessionId: _sessionA,
          nowUtc: () => clock,
          store: store,
        );
        first.startForCompletedSet(
          sessionExercise: _sessionExercise(
            id: _row1,
            exerciseId: benchPress.id,
            targetRestSeconds: 120,
          ),
          catalogExercise: benchPress,
          exerciseName: benchPress.name,
          setEventKey: 'set-1',
        );
        await Future<void>.delayed(Duration.zero);
        first.dispose();

        // Advance clock by 30s and restore in the same owner & session.
        clock = clock.add(const Duration(seconds: 30));
        final restoredSame = ActiveRestTimerController(
          ownerUserId: _ownerA,
          sessionId: _sessionA,
          nowUtc: () => clock,
          store: store,
        );
        addTearDown(restoredSame.dispose);
        await restoredSame.restore();
        expect(restoredSame.state.status, ActiveRestTimerStatus.running);
        expect(restoredSame.state.remainingSeconds, 90);
        expect(
          restoredSame.state.durationSource,
          RestDurationSource.templateOverride,
        );

        // Must NOT leak into a different session for the same owner.
        final otherSession = ActiveRestTimerController(
          ownerUserId: _ownerA,
          sessionId: _sessionB,
          nowUtc: () => clock,
          store: store,
        );
        addTearDown(otherSession.dispose);
        await otherSession.restore();
        expect(otherSession.state.isIdle, isTrue);

        // Must NOT leak into a different owner account.
        final otherAccount = ActiveRestTimerController(
          ownerUserId: _ownerB,
          sessionId: _sessionA,
          nowUtc: () => clock,
          store: store,
        );
        addTearDown(otherAccount.dispose);
        await otherAccount.restore();
        expect(otherAccount.state.isIdle, isTrue);

        // Corrupt JSON fails closed cleanly.
        for (final key in kv.data.keys.toList()) {
          kv.data[key] = '{not-valid-json';
        }
        final corruptController = ActiveRestTimerController(
          ownerUserId: _ownerA,
          sessionId: _sessionA,
          nowUtc: () => clock,
          store: store,
        );
        addTearDown(corruptController.dispose);
        await corruptController.restore();
        expect(corruptController.state.isIdle, isTrue);
      },
    );
  });

  group('formatting helpers', () {
    test('formatRestCountdown formats M:SS cleanly', () {
      expect(formatRestCountdown(0), '0:00');
      expect(formatRestCountdown(5), '0:05');
      expect(formatRestCountdown(90), '1:30');
      expect(formatRestCountdown(600), '10:00');
    });

    test('formatRestDurationCompact formats compact durations', () {
      expect(formatRestDurationCompact(45), '45s');
      expect(formatRestDurationCompact(60), '1m');
      expect(formatRestDurationCompact(90), '1m 30s');
      expect(formatRestDurationCompact(180), '3m');
    });
  });
}
