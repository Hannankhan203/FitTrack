import 'workout_models.dart';

/// Domain-only persistence boundary; user identity is supplied by the
/// authenticated implementation, never by presentation code.
abstract interface class WorkoutTemplateRepository {
  Future<WorkoutResult<List<WorkoutTemplate>>> listTemplates();
  Future<WorkoutResult<WorkoutTemplate?>> getTemplate(String id);
  Future<WorkoutResult<WorkoutTemplate>> saveTemplate(WorkoutTemplate value);
  Future<WorkoutResult<void>> deleteTemplate(String id);
}

abstract interface class WorkoutSessionRepository {
  Future<WorkoutResult<WorkoutSession>> createSession(
    WorkoutSession session, {
    List<WorkoutSessionExercise> exercises = const [],
  });
  Future<WorkoutResult<WorkoutSession?>> getSession(String id);
  Future<WorkoutResult<WorkoutSession>> updateSession(WorkoutSession session);
  Future<WorkoutResult<WorkoutSession>> completeSession(
    String id,
    DateTime completedAt,
  );
  Future<WorkoutResult<WorkoutSession>> abandonSession(String id);
  Future<WorkoutResult<List<WorkoutSession>>> history({
    int limit = 50,
    DateTime? before,
  });
  Future<WorkoutResult<List<WorkoutSessionExercise>>> sessionExercises(
    String sessionId,
  );
}

abstract interface class WorkoutSetRepository {
  Future<WorkoutResult<List<WorkoutSet>>> listSets(String sessionExerciseId);
  Future<WorkoutResult<WorkoutSet>> saveSet(WorkoutSet set);
  Future<WorkoutResult<void>> deleteSet(String id);
  Future<WorkoutResult<List<WorkoutSet>>> performanceForExercise(
    WorkoutExerciseReference exercise, {
    int limit = 100,
  });
}

sealed class WorkoutResult<T> {
  const WorkoutResult();
}

final class WorkoutSuccess<T> extends WorkoutResult<T> {
  const WorkoutSuccess(this.value);
  final T value;
}

final class WorkoutFailure<T> extends WorkoutResult<T> {
  const WorkoutFailure(this.kind);
  final WorkoutFailureKind kind;
}

enum WorkoutFailureKind {
  unauthenticated,
  permissionDenied,
  ownershipMismatch,
  notFound,
  invalidData,
  conflict,
  unavailable,
  unexpected,
}

class WorkoutRepositories {
  const WorkoutRepositories({
    required this.templates,
    required this.sessions,
    required this.sets,
  });
  final WorkoutTemplateRepository templates;
  final WorkoutSessionRepository sessions;
  final WorkoutSetRepository sets;
}
