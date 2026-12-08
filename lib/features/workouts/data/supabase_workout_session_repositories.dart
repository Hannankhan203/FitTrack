import '../domain/exercise_repository.dart' as exercise_domain;
import '../domain/workout_models.dart';
import '../domain/workout_repositories.dart';
import 'workout_session_gateway.dart';
import 'workout_template_gateway.dart';

typedef WorkoutTemplateLookup =
    Future<WorkoutResult<WorkoutTemplate?>> Function(String id);

/// Session persistence derives its owner from the Supabase session and passes
/// that ID only to owner-filtered reads. RPC writes independently use auth.uid().
class SupabaseWorkoutSessionRepository implements WorkoutSessionRepository {
  const SupabaseWorkoutSessionRepository(
    this._gateway,
    this._exercises, {
    required this._getTemplate,
  });

  final WorkoutSessionGateway _gateway;
  final exercise_domain.ExerciseRepository _exercises;
  final WorkoutTemplateLookup _getTemplate;

  String? get _userId {
    final id = _gateway.authenticatedUserId;
    return id != null && _uuid.hasMatch(id) ? id : null;
  }

  @override
  Future<WorkoutResult<WorkoutSession>> startSession({
    String? templateId,
    String? name,
  }) async {
    final userId = _userId;
    if (userId == null) return _failure(WorkoutFailureKind.unauthenticated);
    if (templateId != null) {
      if (!_uuid.hasMatch(templateId)) {
        return _failure(WorkoutFailureKind.invalidData);
      }
      final templateResult = await _getTemplate(templateId);
      if (!_sameUser(userId)) {
        return _failure(WorkoutFailureKind.ownershipMismatch);
      }
      switch (templateResult) {
        case WorkoutFailure<WorkoutTemplate?>(:final kind):
          return _failure(kind);
        case WorkoutSuccess<WorkoutTemplate?>(value: null):
          return _failure(WorkoutFailureKind.notFound);
        case WorkoutSuccess<WorkoutTemplate?>(:final value):
          for (final entry in value!.exercises) {
            if (!_knownExercise(entry.exercise)) {
              return _failure(WorkoutFailureKind.invalidData);
            }
          }
      }
    }
    final cleanedName = name?.trim();
    if (cleanedName != null &&
        (cleanedName.isEmpty || cleanedName.length > 100)) {
      return _failure(WorkoutFailureKind.invalidData);
    }
    try {
      final row = await _gateway.startSession(
        userId,
        templateId: templateId,
        name: cleanedName,
      );
      if (!_sameUser(userId)) {
        return _failure(WorkoutFailureKind.ownershipMismatch);
      }
      final session = _parseSession(row, userId);
      if (session == null) return _failure(WorkoutFailureKind.invalidData);
      return WorkoutSuccess(session);
    } on WorkoutGatewayException catch (error) {
      return _failure(_map(error.kind));
    } on WorkoutValidationException {
      return _failure(WorkoutFailureKind.invalidData);
    } catch (_) {
      return _failure(
        _sameUser(userId)
            ? WorkoutFailureKind.unexpected
            : WorkoutFailureKind.ownershipMismatch,
      );
    }
  }

  @override
  Future<WorkoutResult<WorkoutSession?>> activeSession() async {
    final userId = _userId;
    if (userId == null) return _failure(WorkoutFailureKind.unauthenticated);
    try {
      final row = await _gateway.selectActiveSession(userId);
      if (!_sameUser(userId)) {
        return _failure(WorkoutFailureKind.ownershipMismatch);
      }
      if (row == null) return const WorkoutSuccess(null);
      final session = _parseSession(row, userId);
      return session == null
          ? _failure(WorkoutFailureKind.invalidData)
          : WorkoutSuccess(session);
    } on WorkoutGatewayException catch (error) {
      return _failure(_map(error.kind));
    } catch (_) {
      return _failure(
        _sameUser(userId)
            ? WorkoutFailureKind.unexpected
            : WorkoutFailureKind.ownershipMismatch,
      );
    }
  }

  @override
  Future<WorkoutResult<WorkoutSession?>> getSession(String id) async {
    final userId = _userId;
    if (userId == null) return _failure(WorkoutFailureKind.unauthenticated);
    if (!_uuid.hasMatch(id)) return _failure(WorkoutFailureKind.invalidData);
    try {
      final row = await _gateway.selectSession(userId, id);
      if (!_sameUser(userId)) {
        return _failure(WorkoutFailureKind.ownershipMismatch);
      }
      if (row == null) return const WorkoutSuccess(null);
      final session = _parseSession(row, userId);
      return session == null
          ? _failure(WorkoutFailureKind.invalidData)
          : WorkoutSuccess(session);
    } on WorkoutGatewayException catch (error) {
      return _failure(_map(error.kind));
    } catch (_) {
      return _failure(
        _sameUser(userId)
            ? WorkoutFailureKind.unexpected
            : WorkoutFailureKind.ownershipMismatch,
      );
    }
  }

  @override
  Future<WorkoutResult<WorkoutSession>> updateSession(
    String id, {
    required String name,
    required String? notes,
  }) async {
    final userId = _userId;
    if (userId == null) return _failure(WorkoutFailureKind.unauthenticated);
    final cleanName = name.trim();
    if (!_uuid.hasMatch(id) ||
        cleanName.isEmpty ||
        cleanName.length > 100 ||
        (notes?.trim().length ?? 0) > 1000) {
      return _failure(WorkoutFailureKind.invalidData);
    }
    try {
      final row = await _gateway.updateActiveSession(
        userId,
        id,
        cleanName,
        notes?.trim().isEmpty == true ? null : notes?.trim(),
      );
      if (!_sameUser(userId)) {
        return _failure(WorkoutFailureKind.ownershipMismatch);
      }
      final session = _parseSession(row, userId);
      return session == null
          ? _failure(WorkoutFailureKind.invalidData)
          : WorkoutSuccess(session);
    } on WorkoutGatewayException catch (error) {
      return _failure(_map(error.kind));
    } catch (_) {
      return _failure(
        _sameUser(userId)
            ? WorkoutFailureKind.unexpected
            : WorkoutFailureKind.ownershipMismatch,
      );
    }
  }

  @override
  Future<WorkoutResult<WorkoutSession>> completeSession(String id) =>
      _finish(id, 'completed');

  @override
  Future<WorkoutResult<WorkoutSession>> abandonSession(String id) =>
      _finish(id, 'abandoned');

  Future<WorkoutResult<WorkoutSession>> _finish(
    String id,
    String status,
  ) async {
    final userId = _userId;
    if (userId == null) return _failure(WorkoutFailureKind.unauthenticated);
    if (!_uuid.hasMatch(id)) return _failure(WorkoutFailureKind.invalidData);
    try {
      final row = await _gateway.finishSession(userId, id, status);
      if (!_sameUser(userId)) {
        return _failure(WorkoutFailureKind.ownershipMismatch);
      }
      final session = _parseSession(row, userId);
      return session == null
          ? _failure(WorkoutFailureKind.invalidData)
          : WorkoutSuccess(session);
    } on WorkoutGatewayException catch (error) {
      return _failure(_map(error.kind));
    } catch (_) {
      return _failure(
        _sameUser(userId)
            ? WorkoutFailureKind.unexpected
            : WorkoutFailureKind.ownershipMismatch,
      );
    }
  }

  @override
  Future<WorkoutResult<List<WorkoutSessionExercise>>> sessionExercises(
    String sessionId,
  ) async {
    final userId = _userId;
    if (userId == null) return _failure(WorkoutFailureKind.unauthenticated);
    if (!_uuid.hasMatch(sessionId)) {
      return _failure(WorkoutFailureKind.invalidData);
    }
    try {
      final rows = await _gateway.selectSessionExercises(userId, sessionId);
      if (!_sameUser(userId)) {
        return _failure(WorkoutFailureKind.ownershipMismatch);
      }
      final result = <WorkoutSessionExercise>[];
      for (final row in rows) {
        final item = _parseExercise(row, sessionId, userId);
        if (item == null) return _failure(WorkoutFailureKind.invalidData);
        result.add(item);
      }
      return WorkoutSuccess(List.unmodifiable(result));
    } on WorkoutGatewayException catch (error) {
      return _failure(_map(error.kind));
    } on WorkoutValidationException {
      return _failure(WorkoutFailureKind.invalidData);
    } catch (_) {
      return _failure(
        _sameUser(userId)
            ? WorkoutFailureKind.unexpected
            : WorkoutFailureKind.ownershipMismatch,
      );
    }
  }

  @override
  Future<WorkoutResult<WorkoutSessionExercise>> addExercise(
    String sessionId,
    WorkoutSessionExerciseDraft draft,
  ) async {
    final userId = _userId;
    if (userId == null) return _failure(WorkoutFailureKind.unauthenticated);
    if (!_uuid.hasMatch(sessionId)) {
      return _failure(WorkoutFailureKind.invalidData);
    }
    if (draft.exercise.isCustom && draft.exercise.ownerUserId != userId) {
      return _failure(WorkoutFailureKind.ownershipMismatch);
    }
    if (!_knownExercise(draft.exercise)) {
      return _failure(WorkoutFailureKind.invalidData);
    }
    try {
      final row = await _gateway.addSessionExercise(userId, sessionId, {
        ...draft.exercise.toJson(),
        'planned_sets': draft.plannedSets,
        'target_repetitions': draft.targetRepetitions,
        'target_weight_kg': draft.targetWeightKg,
        'notes': draft.notes?.trim().isEmpty == true
            ? null
            : draft.notes?.trim(),
      });
      if (!_sameUser(userId)) {
        return _failure(WorkoutFailureKind.ownershipMismatch);
      }
      final item = _parseExercise(row, sessionId, userId);
      return item == null
          ? _failure(WorkoutFailureKind.invalidData)
          : WorkoutSuccess(item);
    } on WorkoutGatewayException catch (error) {
      return _failure(_map(error.kind));
    } catch (_) {
      return _failure(
        _sameUser(userId)
            ? WorkoutFailureKind.unexpected
            : WorkoutFailureKind.ownershipMismatch,
      );
    }
  }

  @override
  Future<WorkoutResult<void>> removeExercise(
    String sessionId,
    String sessionExerciseId,
  ) async {
    final userId = _userId;
    if (userId == null) return _failure(WorkoutFailureKind.unauthenticated);
    if (!_uuid.hasMatch(sessionId) || !_uuid.hasMatch(sessionExerciseId)) {
      return _failure(WorkoutFailureKind.invalidData);
    }
    try {
      await _gateway.removeSessionExercise(
        userId,
        sessionId,
        sessionExerciseId,
      );
      return _sameUser(userId)
          ? const WorkoutSuccess(null)
          : _failure(WorkoutFailureKind.ownershipMismatch);
    } on WorkoutGatewayException catch (error) {
      return _failure(_map(error.kind));
    } catch (_) {
      return _failure(
        _sameUser(userId)
            ? WorkoutFailureKind.unexpected
            : WorkoutFailureKind.ownershipMismatch,
      );
    }
  }

  @override
  Future<WorkoutResult<List<WorkoutSessionExercise>>> reorderExercises(
    String sessionId,
    List<String> sessionExerciseIds,
  ) async {
    final userId = _userId;
    if (userId == null) return _failure(WorkoutFailureKind.unauthenticated);
    if (!_uuid.hasMatch(sessionId) ||
        sessionExerciseIds.any((id) => !_uuid.hasMatch(id)) ||
        sessionExerciseIds.toSet().length != sessionExerciseIds.length) {
      return _failure(WorkoutFailureKind.invalidData);
    }
    try {
      final rows = await _gateway.reorderSessionExercises(
        userId,
        sessionId,
        sessionExerciseIds,
      );
      if (!_sameUser(userId)) {
        return _failure(WorkoutFailureKind.ownershipMismatch);
      }
      final values = rows.map((row) => _parseExercise(row, sessionId, userId));
      if (values.any((item) => item == null)) {
        return _failure(WorkoutFailureKind.invalidData);
      }
      return WorkoutSuccess(
        List.unmodifiable(values.cast<WorkoutSessionExercise>()),
      );
    } on WorkoutGatewayException catch (error) {
      return _failure(_map(error.kind));
    } catch (_) {
      return _failure(
        _sameUser(userId)
            ? WorkoutFailureKind.unexpected
            : WorkoutFailureKind.ownershipMismatch,
      );
    }
  }

  WorkoutSession? _parseSession(WorkoutDataRow row, String userId) {
    if (row['owner_user_id'] != userId) return null;
    return WorkoutSession.fromJson(row);
  }

  WorkoutSessionExercise? _parseExercise(
    WorkoutDataRow row,
    String sessionId,
    String userId,
  ) {
    if (row['owner_user_id'] != userId || row['session_id'] != sessionId) {
      return null;
    }
    final exercise = WorkoutExerciseReference.fromJson(row);
    if (exercise.isCustom && exercise.ownerUserId != userId) return null;
    if (!exercise.isCustom && !_knownExercise(exercise)) return null;
    return WorkoutSessionExercise.fromJson(row);
  }

  bool _knownExercise(WorkoutExerciseReference reference) {
    if (!reference.isCustom) {
      return _exercises.getBuiltInExerciseById(reference.exerciseId) != null;
    }
    return reference.ownerUserId == _userId;
  }

  bool _sameUser(String id) => _gateway.authenticatedUserId == id;

  WorkoutFailureKind _map(WorkoutGatewayFailureKind kind) => switch (kind) {
    WorkoutGatewayFailureKind.permissionDenied =>
      WorkoutFailureKind.permissionDenied,
    WorkoutGatewayFailureKind.notFound => WorkoutFailureKind.notFound,
    WorkoutGatewayFailureKind.invalidData => WorkoutFailureKind.invalidData,
    WorkoutGatewayFailureKind.conflict => WorkoutFailureKind.conflict,
    WorkoutGatewayFailureKind.unavailable => WorkoutFailureKind.unavailable,
  };

  WorkoutFailure<T> _failure<T>(WorkoutFailureKind kind) =>
      WorkoutFailure<T>(kind);
}

class SupabaseWorkoutSetRepository implements WorkoutSetRepository {
  const SupabaseWorkoutSetRepository(this._gateway);
  final WorkoutSessionGateway _gateway;

  String? get _userId {
    final id = _gateway.authenticatedUserId;
    return id != null && _uuid.hasMatch(id) ? id : null;
  }

  @override
  Future<WorkoutResult<List<WorkoutSet>>> listSets(
    String sessionExerciseId,
  ) async {
    final userId = _userId;
    if (userId == null) return _failure(WorkoutFailureKind.unauthenticated);
    if (!_uuid.hasMatch(sessionExerciseId)) {
      return _failure(WorkoutFailureKind.invalidData);
    }
    try {
      final rows = await _gateway.selectSets(userId, sessionExerciseId);
      if (!_sameUser(userId)) {
        return _failure(WorkoutFailureKind.ownershipMismatch);
      }
      final sets = <WorkoutSet>[];
      for (final row in rows) {
        if (row['owner_user_id'] != userId ||
            row['session_exercise_id'] != sessionExerciseId) {
          return _failure(WorkoutFailureKind.invalidData);
        }
        sets.add(WorkoutSet.fromJson(row));
      }
      return WorkoutSuccess(List.unmodifiable(sets));
    } on WorkoutGatewayException catch (error) {
      return _failure(_map(error.kind));
    } on WorkoutValidationException {
      return _failure(WorkoutFailureKind.invalidData);
    } catch (_) {
      return _failure(
        _sameUser(userId)
            ? WorkoutFailureKind.unexpected
            : WorkoutFailureKind.ownershipMismatch,
      );
    }
  }

  @override
  Future<WorkoutResult<WorkoutSet>> saveSet(
    String sessionExerciseId,
    WorkoutSetDraft draft,
  ) async {
    final userId = _userId;
    if (userId == null) return _failure(WorkoutFailureKind.unauthenticated);
    if (!_uuid.hasMatch(sessionExerciseId)) {
      return _failure(WorkoutFailureKind.invalidData);
    }
    try {
      final row = await _gateway.saveSet(userId, sessionExerciseId, {
        'id': draft.id,
        'repetitions': draft.repetitions,
        'weight_kg': draft.weightKg,
        'is_completed': draft.isCompleted,
        'notes': draft.notes?.trim().isEmpty == true
            ? null
            : draft.notes?.trim(),
      });
      if (!_sameUser(userId)) {
        return _failure(WorkoutFailureKind.ownershipMismatch);
      }
      if (row['owner_user_id'] != userId ||
          row['session_exercise_id'] != sessionExerciseId) {
        return _failure(WorkoutFailureKind.invalidData);
      }
      return WorkoutSuccess(WorkoutSet.fromJson(row));
    } on WorkoutGatewayException catch (error) {
      return _failure(_map(error.kind));
    } on WorkoutValidationException {
      return _failure(WorkoutFailureKind.invalidData);
    } catch (_) {
      return _failure(
        _sameUser(userId)
            ? WorkoutFailureKind.unexpected
            : WorkoutFailureKind.ownershipMismatch,
      );
    }
  }

  @override
  Future<WorkoutResult<void>> deleteSet(String id) async {
    final userId = _userId;
    if (userId == null) return _failure(WorkoutFailureKind.unauthenticated);
    if (!_uuid.hasMatch(id)) return _failure(WorkoutFailureKind.invalidData);
    try {
      await _gateway.deleteSet(userId, id);
      return _sameUser(userId)
          ? const WorkoutSuccess(null)
          : _failure(WorkoutFailureKind.ownershipMismatch);
    } on WorkoutGatewayException catch (error) {
      return _failure(_map(error.kind));
    } catch (_) {
      return _failure(
        _sameUser(userId)
            ? WorkoutFailureKind.unexpected
            : WorkoutFailureKind.ownershipMismatch,
      );
    }
  }

  bool _sameUser(String id) => _gateway.authenticatedUserId == id;
  WorkoutFailureKind _map(WorkoutGatewayFailureKind kind) => switch (kind) {
    WorkoutGatewayFailureKind.permissionDenied =>
      WorkoutFailureKind.permissionDenied,
    WorkoutGatewayFailureKind.notFound => WorkoutFailureKind.notFound,
    WorkoutGatewayFailureKind.invalidData => WorkoutFailureKind.invalidData,
    WorkoutGatewayFailureKind.conflict => WorkoutFailureKind.conflict,
    WorkoutGatewayFailureKind.unavailable => WorkoutFailureKind.unavailable,
  };
  WorkoutFailure<T> _failure<T>(WorkoutFailureKind kind) =>
      WorkoutFailure<T>(kind);
}

final RegExp _uuid = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
);
