import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/features/workouts/domain/workout_models.dart';
import 'package:fittrack/features/workouts/domain/workout_repositories.dart';
import 'package:fittrack/features/workouts/presentation/workout_repository_scope.dart';

class _Templates implements WorkoutTemplateRepository {
  @override
  Future<WorkoutResult<List<WorkoutTemplate>>> listTemplates() async =>
      const WorkoutSuccess([]);
  @override
  Future<WorkoutResult<WorkoutTemplate?>> getTemplate(String id) async =>
      const WorkoutSuccess(null);
  @override
  Future<WorkoutResult<WorkoutTemplate>> saveTemplate(
    WorkoutTemplate value,
  ) async => WorkoutSuccess(value);
  @override
  Future<WorkoutResult<void>> deleteTemplate(String id) async =>
      const WorkoutSuccess(null);
}

class _Sessions implements WorkoutSessionRepository {
  @override
  Future<WorkoutResult<WorkoutSession>> createSession(
    WorkoutSession session, {
    List<WorkoutSessionExercise> exercises = const [],
  }) async => WorkoutSuccess(session);
  @override
  Future<WorkoutResult<WorkoutSession?>> getSession(String id) async =>
      const WorkoutSuccess(null);
  @override
  Future<WorkoutResult<WorkoutSession>> updateSession(
    WorkoutSession session,
  ) async => WorkoutSuccess(session);
  @override
  Future<WorkoutResult<WorkoutSession>> completeSession(
    String id,
    DateTime completedAt,
  ) async => throw UnimplementedError();
  @override
  Future<WorkoutResult<WorkoutSession>> abandonSession(String id) async =>
      throw UnimplementedError();
  @override
  Future<WorkoutResult<List<WorkoutSession>>> history({
    int limit = 50,
    DateTime? before,
  }) async => const WorkoutSuccess([]);
  @override
  Future<WorkoutResult<List<WorkoutSessionExercise>>> sessionExercises(
    String sessionId,
  ) async => const WorkoutSuccess([]);
}

class _Sets implements WorkoutSetRepository {
  @override
  Future<WorkoutResult<List<WorkoutSet>>> listSets(
    String sessionExerciseId,
  ) async => const WorkoutSuccess([]);
  @override
  Future<WorkoutResult<WorkoutSet>> saveSet(WorkoutSet set) async =>
      WorkoutSuccess(set);
  @override
  Future<WorkoutResult<void>> deleteSet(String id) async =>
      const WorkoutSuccess(null);
  @override
  Future<WorkoutResult<List<WorkoutSet>>> performanceForExercise(
    WorkoutExerciseReference exercise, {
    int limit = 100,
  }) async => const WorkoutSuccess([]);
}

void main() {
  testWidgets(
    'scope exposes injected repositories and supports unconfigured startup',
    (tester) async {
      final repos = WorkoutRepositories(
        templates: _Templates(),
        sessions: _Sessions(),
        sets: _Sets(),
      );
      WorkoutRepositories? observed;
      await tester.pumpWidget(
        WorkoutRepositoryScope(
          repositories: repos,
          child: Builder(
            builder: (context) {
              observed = WorkoutRepositoryScope.maybeOf(context);
              return const SizedBox();
            },
          ),
        ),
      );
      expect(observed, same(repos));
      await tester.pumpWidget(
        const WorkoutRepositoryScope(repositories: null, child: SizedBox()),
      );
      expect(
        WorkoutRepositoryScope.maybeOf(tester.element(find.byType(SizedBox))),
        isNull,
      );
    },
  );
}
