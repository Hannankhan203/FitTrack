import 'package:supabase_flutter/supabase_flutter.dart';

typedef WorkoutDataRow = Map<String, dynamic>;

enum WorkoutGatewayFailureKind {
  permissionDenied,
  notFound,
  invalidData,
  unavailable,
  conflict,
}

class WorkoutGatewayException implements Exception {
  const WorkoutGatewayException(this.kind);
  final WorkoutGatewayFailureKind kind;
}

abstract interface class WorkoutTemplateGateway {
  String? get authenticatedUserId;
  Future<List<WorkoutDataRow>> selectTemplates(String userId);
  Future<WorkoutDataRow?> selectTemplate(String userId, String templateId);
  Future<WorkoutDataRow> insertTemplateWithExercises(
    String userId,
    WorkoutDataRow values,
    List<WorkoutDataRow> rows,
  );
  Future<WorkoutDataRow?> updateTemplateWithExercises(
    String userId,
    String templateId,
    WorkoutDataRow values,
    List<WorkoutDataRow> rows,
  );
  Future<bool> deleteTemplate(String userId, String templateId);
  Future<List<WorkoutDataRow>> selectExercises(
    String userId,
    String templateId,
  );
  Future<List<WorkoutDataRow>> selectExercisesForTemplates(
    String userId,
    List<String> templateIds,
  );
  Future<bool> customExerciseExists(String userId, String exerciseId);
}

/// Supabase gateway. Every operation adds an owner predicate in addition to RLS.
class SupabaseWorkoutTemplateGateway implements WorkoutTemplateGateway {
  const SupabaseWorkoutTemplateGateway(this._client);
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
  Future<List<WorkoutDataRow>> selectTemplates(String userId) async =>
      _guard(() async {
        _requireUser(userId);
        return await _client
            .from('workout_templates')
            .select()
            .eq('owner_user_id', userId)
            .order('updated_at', ascending: false);
      });

  @override
  Future<WorkoutDataRow?> selectTemplate(
    String userId,
    String templateId,
  ) async => _guard(() async {
    _requireUser(userId);
    return await _client
        .from('workout_templates')
        .select()
        .eq('owner_user_id', userId)
        .eq('id', templateId)
        .maybeSingle();
  });

  @override
  Future<WorkoutDataRow> insertTemplateWithExercises(
    String userId,
    WorkoutDataRow values,
    List<WorkoutDataRow> rows,
  ) async => _guard(() async {
    _requireUser(userId);
    final result = await _client.rpc(
      'fittrack_create_workout_template',
      params: {
        'p_name': values['name'],
        'p_description': values['description'],
        'p_exercises': rows,
      },
    );
    return Map<String, dynamic>.from(result as Map);
  });

  @override
  Future<WorkoutDataRow?> updateTemplateWithExercises(
    String userId,
    String templateId,
    WorkoutDataRow values,
    List<WorkoutDataRow> rows,
  ) async => _guard(() async {
    _requireUser(userId);
    final result = await _client.rpc(
      'fittrack_update_workout_template',
      params: {
        'p_template_id': templateId,
        'p_name': values['name'],
        'p_description': values['description'],
        'p_exercises': rows,
      },
    );
    return result == null ? null : Map<String, dynamic>.from(result as Map);
  });

  @override
  Future<bool> deleteTemplate(String userId, String templateId) async =>
      _guard(() async {
        _requireUser(userId);
        return (await _client
                .from('workout_templates')
                .delete()
                .eq('owner_user_id', userId)
                .eq('id', templateId)
                .select('id'))
            .isNotEmpty;
      });

  @override
  Future<List<WorkoutDataRow>> selectExercises(
    String userId,
    String templateId,
  ) async => _guard(() async {
    _requireUser(userId);
    return await _client
        .from('workout_template_exercises')
        .select()
        .eq('owner_user_id', userId)
        .eq('template_id', templateId)
        .order('exercise_order');
  });

  @override
  Future<List<WorkoutDataRow>> selectExercisesForTemplates(
    String userId,
    List<String> templateIds,
  ) async => _guard(() async {
    _requireUser(userId);
    if (templateIds.isEmpty) return <WorkoutDataRow>[];
    return await _client
        .from('workout_template_exercises')
        .select()
        .eq('owner_user_id', userId)
        .inFilter('template_id', templateIds)
        .order('template_id')
        .order('exercise_order');
  });

  @override
  Future<bool> customExerciseExists(String userId, String exerciseId) async =>
      _guard(() async {
        _requireUser(userId);
        return await _client
                .from('custom_exercises')
                .select('id')
                .eq('user_id', userId)
                .eq('id', exerciseId)
                .maybeSingle() !=
            null;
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
      if (error.code == '23505' || error.code == '23503') {
        throw const WorkoutGatewayException(WorkoutGatewayFailureKind.conflict);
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
