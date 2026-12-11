import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/exercise_repository.dart';

typedef ExerciseDataRow = Map<String, dynamic>;

abstract interface class CustomExerciseGateway {
  String? get authenticatedUserId;

  Future<List<ExerciseDataRow>> selectOwned(String userId);

  Future<ExerciseDataRow> insertOwned(String userId, ExerciseDataRow row);

  Future<ExerciseDataRow?> updateOwned(
    String userId,
    String exerciseId,
    ExerciseDataRow row,
  );

  Future<bool> deleteOwned(String userId, String exerciseId);
}

class CustomExerciseGatewayException implements Exception {
  const CustomExerciseGatewayException(this.kind);

  final ExerciseRepositoryFailureKind kind;
}

/// Supabase adapter for the user's custom exercise records only.
class SupabaseCustomExerciseGateway implements CustomExerciseGateway {
  const SupabaseCustomExerciseGateway(this._client);

  final SupabaseClient _client;

  @override
  String? get authenticatedUserId => _client.auth.currentUser?.id;

  void _requireOwner(String userId) {
    if (authenticatedUserId != userId) {
      throw const CustomExerciseGatewayException(
        ExerciseRepositoryFailureKind.permissionDenied,
      );
    }
  }

  @override
  Future<List<ExerciseDataRow>> selectOwned(String userId) async {
    _requireOwner(userId);
    try {
      return await _client
          .from('custom_exercises')
          .select()
          .eq('user_id', userId)
          .order('name');
    } on PostgrestException catch (error) {
      if (error.code == '42501') {
        throw const CustomExerciseGatewayException(
          ExerciseRepositoryFailureKind.permissionDenied,
        );
      }
      if (error.code?.startsWith('22') == true ||
          error.code?.startsWith('23') == true) {
        throw const CustomExerciseGatewayException(
          ExerciseRepositoryFailureKind.invalidData,
        );
      }
      throw const CustomExerciseGatewayException(
        ExerciseRepositoryFailureKind.unavailable,
      );
    } on Exception {
      throw const CustomExerciseGatewayException(
        ExerciseRepositoryFailureKind.unavailable,
      );
    }
  }

  @override
  Future<ExerciseDataRow> insertOwned(
    String userId,
    ExerciseDataRow row,
  ) async {
    _requireOwner(userId);
    try {
      return await _client
          .from('custom_exercises')
          .insert({...row, 'user_id': userId})
          .select()
          .single();
    } on PostgrestException catch (error) {
      throw _mapPostgrestError(error);
    } on Exception {
      throw const CustomExerciseGatewayException(
        ExerciseRepositoryFailureKind.unavailable,
      );
    }
  }

  @override
  Future<ExerciseDataRow?> updateOwned(
    String userId,
    String exerciseId,
    ExerciseDataRow row,
  ) async {
    _requireOwner(userId);
    try {
      final rows = await _client
          .from('custom_exercises')
          .update(row)
          .eq('id', exerciseId)
          .eq('user_id', userId)
          .select();
      return rows.isEmpty ? null : rows.single;
    } on PostgrestException catch (error) {
      throw _mapPostgrestError(error);
    } on Exception {
      throw const CustomExerciseGatewayException(
        ExerciseRepositoryFailureKind.unavailable,
      );
    }
  }

  @override
  Future<bool> deleteOwned(String userId, String exerciseId) async {
    _requireOwner(userId);
    try {
      final rows = await _client
          .from('custom_exercises')
          .delete()
          .eq('id', exerciseId)
          .eq('user_id', userId)
          .select('id');
      return rows.isNotEmpty;
    } on PostgrestException catch (error) {
      throw _mapPostgrestError(error);
    } on Exception {
      throw const CustomExerciseGatewayException(
        ExerciseRepositoryFailureKind.unavailable,
      );
    }
  }
}

CustomExerciseGatewayException _mapPostgrestError(PostgrestException error) {
  if (error.code == '42501') {
    return const CustomExerciseGatewayException(
      ExerciseRepositoryFailureKind.permissionDenied,
    );
  }
  if (error.code == '23505') {
    return const CustomExerciseGatewayException(
      ExerciseRepositoryFailureKind.duplicateName,
    );
  }
  if (error.code?.startsWith('22') == true ||
      error.code?.startsWith('23') == true) {
    return const CustomExerciseGatewayException(
      ExerciseRepositoryFailureKind.invalidData,
    );
  }
  return const CustomExerciseGatewayException(
    ExerciseRepositoryFailureKind.unavailable,
  );
}
