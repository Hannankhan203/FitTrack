import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'workout_template_gateway.dart';

abstract interface class WorkoutSessionGateway {
  String? get authenticatedUserId;
  Future<WorkoutDataRow> logManualExercise(
    String userId,
    WorkoutDataRow values,
    List<WorkoutDataRow> sets,
  );
  Future<WorkoutDataRow> logManualTemplate(
    String userId,
    String templateId,
    List<WorkoutDataRow> exercises,
    int? recordedDurationSeconds, {
    String durationSource = 'none',
  });
  Future<void> deleteManualExercise(String userId, String sessionId);
  Future<WorkoutDataRow> startSession(
    String userId, {
    String? templateId,
    String? name,
  });
  Future<WorkoutDataRow?> selectActiveSession(String userId);
  Future<WorkoutDataRow?> selectSession(String userId, String sessionId);
  Future<List<WorkoutDataRow>> selectHistory(
    String userId, {
    String? status,
    DateTime? from,
    DateTime? through,
    DateTime? before,
    String? beforeId,
    required int limit,
  });
  Future<WorkoutDataRow> updateActiveSession(
    String userId,
    String sessionId,
    String name,
    String? notes,
  );
  Future<WorkoutDataRow> finishSession(
    String userId,
    String sessionId,
    String status, {
    int? recordedDurationSeconds,
    String durationSource = 'none',
  });
  Future<List<WorkoutDataRow>> selectSessionExercises(
    String userId,
    String sessionId,
  );
  Future<List<WorkoutDataRow>> selectExercisesForSessions(
    String userId,
    List<String> sessionIds,
  );
  Future<List<WorkoutDataRow>> selectSetsForExercises(
    String userId,
    List<String> sessionExerciseIds,
  );
  Future<List<WorkoutDataRow>> selectPreviousPerformance(
    String userId,
    String sessionId,
  );
  Future<List<WorkoutDataRow>> selectAnalytics(
    String userId, {
    DateTime? from,
    DateTime? through,
    DateTime? after,
    String? afterId,
    required int limit,
  });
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
    if (authenticatedUserId?.toLowerCase() != userId.toLowerCase()) {
      throw const WorkoutGatewayException(
        WorkoutGatewayFailureKind.permissionDenied,
      );
    }
  }

  @override
  Future<WorkoutDataRow> logManualExercise(
    String userId,
    WorkoutDataRow values,
    List<WorkoutDataRow> sets,
  ) async => _guard(() async {
    _requireUser(userId);
    final result = await _client.rpc(
      'fittrack_log_manual_strength_exercise_v2',
      params: {
        'p_exercise_id': values['exercise_id'],
        'p_exercise_source': values['exercise_source'],
        'p_exercise_owner_id': values['exercise_owner_id'],
        'p_exercise_name': values['exercise_name'],
        'p_recorded_duration_seconds': values['recorded_duration_seconds'],
        'p_duration_source': values['duration_source'],
        'p_sets': sets,
      },
    );
    return decodeManualExerciseRpcRow(result);
  });

  @override
  Future<WorkoutDataRow> logManualTemplate(
    String userId,
    String templateId,
    List<WorkoutDataRow> exercises,
    int? recordedDurationSeconds, {
    String durationSource = 'none',
  }) async => _guard(() async {
    _requireUser(userId);
    final result = await _client.rpc(
      'fittrack_log_manual_strength_template_v2',
      params: {
        'p_template_id': templateId,
        'p_exercises': exercises,
        'p_recorded_duration_seconds': recordedDurationSeconds,
        'p_duration_source': durationSource,
      },
    );
    return decodeSingleRpcRow(result);
  });

  @override
  Future<void> deleteManualExercise(String userId, String sessionId) async =>
      _guard(() async {
        _requireUser(userId);
        await _client.rpc(
          'fittrack_delete_manual_strength_exercise',
          params: {'p_session_id': sessionId},
        );
      });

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
    return decodeSingleRpcRow(result);
  });

  @override
  Future<WorkoutDataRow?> selectActiveSession(String userId) async =>
      _guard(() async {
        _requireUser(userId);
        return await _client
            .from('workout_sessions')
            .select()
            .eq('owner_user_id', userId)
            .eq('status', 'unfinished')
            .maybeSingle();
      });

  @override
  Future<WorkoutDataRow?> selectSession(
    String userId,
    String sessionId,
  ) async => _guard(() async {
    _requireUser(userId);
    return await _client
        .from('workout_sessions')
        .select()
        .eq('owner_user_id', userId)
        .eq('id', sessionId)
        .maybeSingle();
  });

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
    return decodeSingleRpcRow(result);
  });

  @override
  Future<List<WorkoutDataRow>> selectHistory(
    String userId, {
    String? status,
    DateTime? from,
    DateTime? through,
    DateTime? before,
    String? beforeId,
    required int limit,
  }) async => _guard(() async {
    _requireUser(userId);
    var query = _client
        .from('workout_sessions')
        .select()
        .eq('owner_user_id', userId)
        .neq('status', 'unfinished');
    if (status != null) query = query.eq('status', status);
    if (from != null) {
      query = query.gte('started_at', from.toUtc().toIso8601String());
    }
    if (through != null) {
      query = query.lte('started_at', through.toUtc().toIso8601String());
    }
    if (before != null && beforeId != null) {
      final timestamp = before.toUtc().toIso8601String();
      query = query.or(
        'started_at.lt.$timestamp,and(started_at.eq.$timestamp,id.lt.$beforeId)',
      );
    }
    return await query
        .order('started_at', ascending: false)
        .order('id', ascending: false)
        .limit(limit);
  });

  @override
  Future<WorkoutDataRow> finishSession(
    String userId,
    String sessionId,
    String status, {
    int? recordedDurationSeconds,
    String durationSource = 'none',
  }) async => _guard(() async {
    _requireUser(userId);
    final result = await _client.rpc(
      'fittrack_finish_workout_session_v2',
      params: {
        'p_session_id': sessionId,
        'p_status': status,
        'p_recorded_duration_seconds': recordedDurationSeconds,
        'p_duration_source': durationSource,
      },
    );
    return decodeSingleRpcRow(result);
  });

  @override
  Future<List<WorkoutDataRow>> selectSessionExercises(
    String userId,
    String sessionId,
  ) async => _guard(() async {
    _requireUser(userId);
    return await _client
        .from('workout_session_exercises')
        .select()
        .eq('owner_user_id', userId)
        .eq('session_id', sessionId)
        .order('exercise_order');
  });

  @override
  Future<List<WorkoutDataRow>> selectExercisesForSessions(
    String userId,
    List<String> sessionIds,
  ) async => _guard(() async {
    _requireUser(userId);
    if (sessionIds.isEmpty) return <WorkoutDataRow>[];
    return await _client
        .from('workout_session_exercises')
        .select()
        .eq('owner_user_id', userId)
        .inFilter('session_id', sessionIds)
        .order('session_id')
        .order('exercise_order');
  });

  @override
  Future<List<WorkoutDataRow>> selectSetsForExercises(
    String userId,
    List<String> sessionExerciseIds,
  ) async => _guard(() async {
    _requireUser(userId);
    if (sessionExerciseIds.isEmpty) return <WorkoutDataRow>[];
    return await _client
        .from('workout_sets')
        .select()
        .eq('owner_user_id', userId)
        .inFilter('session_exercise_id', sessionExerciseIds)
        .order('session_exercise_id')
        .order('set_number');
  });

  @override
  Future<List<WorkoutDataRow>> selectPreviousPerformance(
    String userId,
    String sessionId,
  ) async => _guard(() async {
    _requireUser(userId);
    final result = await _client.rpc(
      'fittrack_previous_workout_performance',
      params: {'p_session_id': sessionId},
    );
    return decodeRpcRowList(result);
  });

  @override
  Future<List<WorkoutDataRow>> selectAnalytics(
    String userId, {
    DateTime? from,
    DateTime? through,
    DateTime? after,
    String? afterId,
    required int limit,
  }) async => _guard(() async {
    _requireUser(userId);
    final result = await _client.rpc(
      'fittrack_workout_analytics',
      params: {
        'p_from': from?.toUtc().toIso8601String(),
        'p_through': through?.toUtc().toIso8601String(),
        'p_after': after?.toUtc().toIso8601String(),
        'p_after_id': afterId,
        'p_limit': limit,
      },
    );
    return decodeRpcRowList(result);
  });

  @override
  Future<WorkoutDataRow> addSessionExercise(
    String userId,
    String sessionId,
    WorkoutDataRow values,
  ) async => _guard(() async {
    _requireUser(userId);
    final result = await _client.rpc(
      'fittrack_add_workout_session_exercise_v3',
      params: {
        'p_session_id': sessionId,
        'p_exercise_id': values['exercise_id'],
        'p_exercise_source': values['exercise_source'],
        'p_exercise_owner_id': values['exercise_owner_id'],
        'p_planned_sets': values['planned_sets'],
        'p_target_repetitions': values['target_repetitions'],
        'p_target_weight_kg': values['target_weight_kg'],
        'p_target_load_type': values['target_load_type'],
        'p_target_load_value': values['target_load_value'],
        'p_target_load_unit': values['target_load_unit'],
        'p_target_load_basis': values['target_load_basis'],
        'p_notes': values['notes'],
        'p_target_rest_seconds': values['target_rest_seconds'],
      },
    );
    return decodeSingleRpcRow(result);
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
    return decodeRpcRowList(result);
  });

  @override
  Future<List<WorkoutDataRow>> selectSets(
    String userId,
    String sessionExerciseId,
  ) async => _guard(() async {
    _requireUser(userId);
    return await _client
        .from('workout_sets')
        .select()
        .eq('owner_user_id', userId)
        .eq('session_exercise_id', sessionExerciseId)
        .order('set_number');
  });

  @override
  Future<WorkoutDataRow> saveSet(
    String userId,
    String sessionExerciseId,
    WorkoutDataRow values,
  ) async => _guard(() async {
    _requireUser(userId);
    final result = await _client.rpc(
      'fittrack_save_workout_set_v2',
      params: {
        'p_set_id': values['id'],
        'p_session_exercise_id': sessionExerciseId,
        'p_repetitions': values['repetitions'],
        'p_weight_kg': values['weight_kg'],
        'p_load_type': values['load_type'],
        'p_load_value': values['load_value'],
        'p_load_unit': values['load_unit'],
        'p_load_basis': values['load_basis'],
        'p_is_completed': values['is_completed'],
        'p_notes': values['notes'],
      },
    );
    return decodeSingleRpcRow(result);
  });

  @override
  Future<void> deleteSet(String userId, String setId) async => _guard(() async {
    _requireUser(userId);
    await _client.rpc(
      'fittrack_delete_workout_set',
      params: {'p_set_id': setId},
    );
  });

  /// Decodes a single-row workout RPC payload.
  ///
  /// Accepts either a JSON object or a one-element JSON array containing an
  /// object (in case a deployed function signature or PostgREST response wraps
  /// the single created row in an array). Any null, empty, multi-element, or
  /// malformed payload throws [WorkoutGatewayException] with
  /// [WorkoutGatewayFailureKind.invalidData] instead of leaking a [TypeError].
  @visibleForTesting
  static WorkoutDataRow decodeSingleRpcRow(Object? result) {
    if (result is Map) {
      return _toDataRow(result);
    }
    if (result is List && result.length == 1) {
      final first = result.first;
      if (first is Map) {
        return _toDataRow(first);
      }
    }
    throw const WorkoutGatewayException(WorkoutGatewayFailureKind.invalidData);
  }

  /// Decodes a list-returning workout RPC payload without leaking [TypeError].
  @visibleForTesting
  static List<WorkoutDataRow> decodeRpcRowList(Object? result) {
    if (result is! List) {
      throw const WorkoutGatewayException(
        WorkoutGatewayFailureKind.invalidData,
      );
    }
    final rows = <WorkoutDataRow>[];
    for (final item in result) {
      if (item is! Map) {
        throw const WorkoutGatewayException(
          WorkoutGatewayFailureKind.invalidData,
        );
      }
      rows.add(_toDataRow(item));
    }
    return List<WorkoutDataRow>.unmodifiable(rows);
  }

  /// Backwards-compatible alias kept for manual strength logging tests.
  @visibleForTesting
  static WorkoutDataRow decodeManualExerciseRpcRow(Object? result) =>
      decodeSingleRpcRow(result);

  static WorkoutDataRow _toDataRow(Map<dynamic, dynamic> raw) {
    final row = <String, dynamic>{};
    for (final entry in raw.entries) {
      final key = entry.key;
      if (key is! String) {
        throw const WorkoutGatewayException(
          WorkoutGatewayFailureKind.invalidData,
        );
      }
      row[key] = entry.value;
    }
    return row;
  }

  @visibleForTesting
  static WorkoutGatewayFailureKind mapPostgrestCode(String? code) {
    if (code == '42501') {
      return WorkoutGatewayFailureKind.permissionDenied;
    }
    if (code == '23505') {
      return WorkoutGatewayFailureKind.conflict;
    }
    if (code == '23503') {
      return WorkoutGatewayFailureKind.foreignKeyViolation;
    }
    if (code?.startsWith('22') == true || code?.startsWith('23') == true) {
      return WorkoutGatewayFailureKind.invalidData;
    }
    return WorkoutGatewayFailureKind.unavailable;
  }

  Future<T> _guard<T>(Future<T> Function() operation) async {
    try {
      return await operation();
    } on WorkoutGatewayException {
      rethrow;
    } on PostgrestException catch (error) {
      throw WorkoutGatewayException(mapPostgrestCode(error.code));
    } on Object {
      throw const WorkoutGatewayException(
        WorkoutGatewayFailureKind.unavailable,
      );
    }
  }
}
