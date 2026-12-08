import 'package:supabase_flutter/supabase_flutter.dart';

import 'workout_template_gateway.dart';

abstract interface class WorkoutSessionGateway {
  String? get authenticatedUserId;
  Future<WorkoutDataRow> startSession(
    String userId, {
    String? templateId,
    String? name,
  });
  Future<WorkoutDataRow?> selectActiveSession(String userId);
  Future<WorkoutDataRow?> selectSession(String userId, String sessionId);
  Future<WorkoutDataRow> updateActiveSession(
    String userId,
    String sessionId,
    String name,
    String? notes,
  );
  Future<WorkoutDataRow> finishSession(
    String userId,
    String sessionId,
    String status,
  );
  Future<List<WorkoutDataRow>> selectSessionExercises(
    String userId,
    String sessionId,
  );
  Future<WorkoutDataRow> addSessionExercise(
    String userId,
    String sessionId,
    WorkoutDataRow values,
  );
  Future<void> removeSessionExercise(
    String userId,
    String sessionId,
    String exerciseId,
  );
  Future<List<WorkoutDataRow>> reorderSessionExercises(
    String userId,
    String sessionId,
    List<String> orderedIds,
  );
  Future<List<WorkoutDataRow>> selectSets(
    String userId,
    String sessionExerciseId,
  );
  Future<WorkoutDataRow> saveSet(
    String userId,
    String sessionExerciseId,
    WorkoutDataRow values,
  );
  Future<void> deleteSet(String userId, String setId);
}

/// Every select includes an owner predicate; mutating RPCs derive auth.uid()
/// again inside PostgreSQL and check the active session before writing.
class SupabaseWorkoutSessionGateway implements WorkoutSessionGateway {
  const SupabaseWorkoutSessionGateway(this._client);
  final SupabaseClient _client;

  @override
  String? get authenticatedUserId => _client.auth.currentUser?.id;

  void _requireUser(String userId) {
    if (authenticatedUserId != userId) {
      throw const WorkoutGatewayException(
        WorkoutGatewayFailureKind.permissionDenied,
      );
    }
  }

  @override
  Future<WorkoutDataRow> startSession(
    String userId, {
    String? templateId,
    String? name,
  }) async => _guard(() async {
    _requireUser(userId);
    final result = await _client.rpc(
      'fittrack_start_workout_session',
      params: {'p_template_id': templateId, 'p_workout_name': name},
    );
    return Map<String, dynamic>.from(result as Map);
  });

  @override
  Future<WorkoutDataRow?> selectActiveSession(String userId) async => _guard(
    () async => await _client
        .from('workout_sessions')
        .select()
        .eq('owner_user_id', userId)
        .eq('status', 'unfinished')
        .maybeSingle(),
  );

  @override
  Future<WorkoutDataRow?> selectSession(
    String userId,
    String sessionId,
  ) async => _guard(
    () async => await _client
        .from('workout_sessions')
        .select()
        .eq('owner_user_id', userId)
        .eq('id', sessionId)
        .maybeSingle(),
  );

  @override
  Future<WorkoutDataRow> updateActiveSession(
    String userId,
    String sessionId,
    String name,
    String? notes,
  ) async => _guard(() async {
    _requireUser(userId);
    final result = await _client.rpc(
      'fittrack_update_active_workout',
      params: {
        'p_session_id': sessionId,
        'p_workout_name': name,
        'p_notes': notes,
      },
    );
    return Map<String, dynamic>.from(result as Map);
  });

  @override
  Future<WorkoutDataRow> finishSession(
    String userId,
    String sessionId,
    String status,
  ) async => _guard(() async {
    _requireUser(userId);
    final result = await _client.rpc(
      'fittrack_finish_workout_session',
      params: {'p_session_id': sessionId, 'p_status': status},
    );
    return Map<String, dynamic>.from(result as Map);
  });

  @override
  Future<List<WorkoutDataRow>> selectSessionExercises(
    String userId,
    String sessionId,
  ) async => _guard(
    () async => await _client
        .from('workout_session_exercises')
        .select()
        .eq('owner_user_id', userId)
        .eq('session_id', sessionId)
        .order('exercise_order'),
  );

  @override
  Future<WorkoutDataRow> addSessionExercise(
    String userId,
    String sessionId,
    WorkoutDataRow values,
  ) async => _guard(() async {
    _requireUser(userId);
    final result = await _client.rpc(
      'fittrack_add_workout_session_exercise',
      params: {
        'p_session_id': sessionId,
        'p_exercise_id': values['exercise_id'],
        'p_exercise_source': values['exercise_source'],
        'p_exercise_owner_id': values['exercise_owner_id'],
        'p_planned_sets': values['planned_sets'],
        'p_target_repetitions': values['target_repetitions'],
        'p_target_weight_kg': values['target_weight_kg'],
        'p_notes': values['notes'],
      },
    );
    return Map<String, dynamic>.from(result as Map);
  });

  @override
  Future<void> removeSessionExercise(
    String userId,
    String sessionId,
    String exerciseId,
  ) async => _guard(() async {
    _requireUser(userId);
    await _client.rpc(
      'fittrack_remove_workout_session_exercise',
      params: {'p_session_id': sessionId, 'p_exercise_id': exerciseId},
    );
  });

  @override
  Future<List<WorkoutDataRow>> reorderSessionExercises(
    String userId,
    String sessionId,
    List<String> orderedIds,
  ) async => _guard(() async {
    _requireUser(userId);
    final result = await _client.rpc(
      'fittrack_reorder_workout_session_exercises',
      params: {'p_session_id': sessionId, 'p_exercise_ids': orderedIds},
    );
    return (result as List)
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList(growable: false);
  });

  @override
  Future<List<WorkoutDataRow>> selectSets(
    String userId,
    String sessionExerciseId,
  ) async => _guard(
    () async => await _client
        .from('workout_sets')
        .select()
        .eq('owner_user_id', userId)
        .eq('session_exercise_id', sessionExerciseId)
        .order('set_number'),
  );

  @override
  Future<WorkoutDataRow> saveSet(
    String userId,
    String sessionExerciseId,
    WorkoutDataRow values,
  ) async => _guard(() async {
    _requireUser(userId);
    final result = await _client.rpc(
      'fittrack_save_workout_set',
      params: {
        'p_set_id': values['id'],
        'p_session_exercise_id': sessionExerciseId,
        'p_repetitions': values['repetitions'],
        'p_weight_kg': values['weight_kg'],
        'p_is_completed': values['is_completed'],
        'p_notes': values['notes'],
      },
    );
    return Map<String, dynamic>.from(result as Map);
  });

  @override
  Future<void> deleteSet(String userId, String setId) async => _guard(() async {
    _requireUser(userId);
    await _client.rpc(
      'fittrack_delete_workout_set',
      params: {'p_set_id': setId},
    );
  });

  Future<T> _guard<T>(Future<T> Function() operation) async {
    try {
      return await operation();
    } on WorkoutGatewayException {
      rethrow;
    } on PostgrestException catch (error) {
      if (error.code == '42501') {
        throw const WorkoutGatewayException(
          WorkoutGatewayFailureKind.permissionDenied,
        );
      }
      if (error.code == '23505') {
        throw const WorkoutGatewayException(WorkoutGatewayFailureKind.conflict);
      }
      if (error.code == '23503') {
        throw const WorkoutGatewayException(WorkoutGatewayFailureKind.notFound);
      }
      if (error.code?.startsWith('22') == true ||
          error.code?.startsWith('23') == true) {
        throw const WorkoutGatewayException(
          WorkoutGatewayFailureKind.invalidData,
        );
      }
      throw const WorkoutGatewayException(
        WorkoutGatewayFailureKind.unavailable,
      );
    } on Exception {
      throw const WorkoutGatewayException(
        WorkoutGatewayFailureKind.unavailable,
      );
    }
  }
}
