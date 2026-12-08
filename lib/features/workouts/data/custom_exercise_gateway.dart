import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/exercise_repository.dart';

typedef ExerciseDataRow = Map<String, dynamic>;

abstract interface class CustomExerciseGateway {
  String? get authenticatedUserId;

  Future<List<ExerciseDataRow>> selectOwned(String userId);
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

  @override
  Future<List<ExerciseDataRow>> selectOwned(String userId) async {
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
}
