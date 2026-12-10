import 'workout_models.dart';

/// Domain-only persistence boundary; user identity is supplied by the
/// authenticated implementation, never by presentation code.
abstract interface class WorkoutTemplateRepository {
  Future<WorkoutResult<List<WorkoutTemplate>>> listTemplates();
  Future<WorkoutResult<WorkoutTemplate?>> getTemplate(String id);
  Future<WorkoutResult<WorkoutTemplate>> createTemplate(
    WorkoutTemplateDraft draft,
  );
  Future<WorkoutResult<WorkoutTemplate>> updateTemplate(
    String id,
    WorkoutTemplateDraft draft,
  );
  Future<WorkoutResult<void>> deleteTemplate(String id);
}

/// User-authored template data. Owner and database IDs are repository-owned.
class WorkoutTemplateDraft {
  WorkoutTemplateDraft({
    required String name,
    String? description,
    List<WorkoutTemplateExerciseDraft> exercises = const [],
  }) : name = name.trim(),
       description = description?.trim().isEmpty == true
           ? null
           : description?.trim(),
       exercises = List.unmodifiable(exercises) {
    if (this.name.isEmpty || this.name.length > 100) {
      throw const WorkoutValidationException('name');
    }
    if (this.description != null && this.description!.length > 1000) {
      throw const WorkoutValidationException('description');
    }
    final refs = <String>{};
    final orders = <int>{};
    for (final exercise in this.exercises) {
      if (!refs.add(
        '${exercise.exercise.isCustom}:${exercise.exercise.exerciseId}',
      )) {
        throw const WorkoutValidationException('duplicate_exercise');
      }
      if (!orders.add(exercise.order)) {
        throw const WorkoutValidationException('duplicate_order');
      }
    }
  }
  final String name;
  final String? description;
  final List<WorkoutTemplateExerciseDraft> exercises;
}

class WorkoutTemplateExerciseDraft {
  WorkoutTemplateExerciseDraft({
    required this.exercise,
    required this.order,
    required this.plannedSets,
    this.targetRepetitions,
    double? targetWeightKg,
    String? notes,
  }) : targetWeightKg = targetWeightKg,
       notes = notes?.trim().isEmpty == true ? null : notes?.trim() {
    if (order < 1 ||
        plannedSets < 1 ||
        (targetRepetitions != null && targetRepetitions! < 1)) {
      throw const WorkoutValidationException('template_exercise_values');
    }
    if (targetWeightKg != null &&
        (!targetWeightKg.isFinite || targetWeightKg < 0)) {
      throw const WorkoutValidationException('target_weight_kg');
    }
    if (this.notes != null && this.notes!.length > 1000) {
      throw const WorkoutValidationException('notes');
    }
  }
  final WorkoutExerciseReference exercise;
  final int order, plannedSets;
  final int? targetRepetitions;
  final double? targetWeightKg;
  final String? notes;
}

abstract interface class WorkoutSessionRepository {
  Future<WorkoutResult<WorkoutSession>> startSession({
    String? templateId,
    String? name,
  });
  Future<WorkoutResult<WorkoutSession?>> activeSession();
  Future<WorkoutResult<WorkoutSession?>> getSession(String id);
  Future<WorkoutResult<WorkoutSession>> updateSession(
    String id, {
    required String name,
    required String? notes,
  });
  Future<WorkoutResult<WorkoutSession>> completeSession(String id);
  Future<WorkoutResult<WorkoutSession>> abandonSession(String id);
  Future<WorkoutResult<List<WorkoutSessionExercise>>> sessionExercises(
    String sessionId,
  );
  Future<WorkoutResult<WorkoutSessionExercise>> addExercise(
    String sessionId,
    WorkoutSessionExerciseDraft draft,
  );
  Future<WorkoutResult<void>> removeExercise(
    String sessionId,
    String sessionExerciseId,
  );
  Future<WorkoutResult<List<WorkoutSessionExercise>>> reorderExercises(
    String sessionId,
    List<String> sessionExerciseIds,
  );
}

/// Bounded, owner-scoped reads used only for historical sessions.
abstract interface class WorkoutHistoryRepository {
  Future<WorkoutResult<List<WorkoutSession>>> history({
    WorkoutSessionStatus? status,
    DateTime? from,
    DateTime? through,
    WorkoutSession? before,
    int limit = 20,
  });

  Future<WorkoutResult<List<WorkoutSessionExercise>>> exercisesForSessions(
    List<String> sessionIds,
  );

  Future<WorkoutResult<List<WorkoutPreviousPerformance>>> previousPerformance(
    String sessionId,
  );
}

/// Additional rows returned with one owner-scoped IN query instead of N+1 reads.
abstract interface class WorkoutSetBatchRepository {
  Future<WorkoutResult<List<WorkoutSet>>> setsForExercises(
    List<String> sessionExerciseIds,
  );
}

class WorkoutPreviousPerformance {
  const WorkoutPreviousPerformance({
    required this.currentExerciseId,
    this.previousSession,
    this.previousExercise,
  });
  final String currentExerciseId;
  final WorkoutSession? previousSession;
  final WorkoutSessionExercise? previousExercise;
}

/// Read-only projection of one completed session and its logged set rows.
/// Multiple rows can reference the same session/exercise; these are query
/// projections over the existing records, not a second persistence model.
class WorkoutAnalyticsRecord {
  const WorkoutAnalyticsRecord({
    required this.session,
    this.exercise,
    this.set,
    this.categoryId,
  });
  final WorkoutSession session;
  final WorkoutSessionExercise? exercise;
  final WorkoutSet? set;
  final String? categoryId;
}

/// Completed workout analytics rows collected from a bounded history read.
final class WorkoutAnalyticsData {
  WorkoutAnalyticsData({
    required List<WorkoutAnalyticsRecord> records,
    this.isPartial = false,
  }) : records = List.unmodifiable(records);

  final List<WorkoutAnalyticsRecord> records;
  final bool isPartial;
}

abstract interface class WorkoutAnalyticsRepository {
  Future<WorkoutResult<WorkoutAnalyticsData>> analytics({
    DateTime? from,
    DateTime? through,
  });
}

class WorkoutSessionExerciseDraft {
  WorkoutSessionExerciseDraft({
    required this.exercise,
    this.plannedSets = 1,
    this.targetRepetitions,
    this.targetWeightKg,
    this.notes,
  }) {
    if (plannedSets < 1 ||
        (targetRepetitions != null && targetRepetitions! < 1)) {
      throw const WorkoutValidationException('session_exercise_values');
    }
    if (targetWeightKg != null &&
        (!targetWeightKg!.isFinite || targetWeightKg! < 0)) {
      throw const WorkoutValidationException('target_weight_kg');
    }
    if (notes != null && notes!.trim().length > 1000) {
      throw const WorkoutValidationException('notes');
    }
  }
  final WorkoutExerciseReference exercise;
  final int plannedSets;
  final int? targetRepetitions;
  final double? targetWeightKg;
  final String? notes;
}

class WorkoutSetDraft {
  WorkoutSetDraft({
    this.id,
    required this.repetitions,
    required this.weightKg,
    this.isCompleted = false,
    this.notes,
  }) {
    if (id != null && !_isUuid(id!)) {
      throw const WorkoutValidationException('id');
    }
    if (repetitions < 1) {
      throw const WorkoutValidationException('repetitions');
    }
    if (!weightKg.isFinite || weightKg < 0) {
      throw const WorkoutValidationException('weight_kg');
    }
    if (notes != null && notes!.trim().length > 1000) {
      throw const WorkoutValidationException('notes');
    }
  }
  final String? id;
  final int repetitions;
  final double weightKg;
  final bool isCompleted;
  final String? notes;
}

abstract interface class WorkoutSetRepository {
  Future<WorkoutResult<List<WorkoutSet>>> listSets(String sessionExerciseId);
  Future<WorkoutResult<WorkoutSet>> saveSet(
    String sessionExerciseId,
    WorkoutSetDraft draft,
  );
  Future<WorkoutResult<void>> deleteSet(String id);
}

bool _isUuid(String value) => RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
).hasMatch(value);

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
    this.sessions,
    this.sets,
  });
  final WorkoutTemplateRepository templates;
  final WorkoutSessionRepository? sessions;
  final WorkoutSetRepository? sets;

  WorkoutAnalyticsRepository? get analytics =>
      sessions is WorkoutAnalyticsRepository
      ? sessions as WorkoutAnalyticsRepository
      : null;
}
