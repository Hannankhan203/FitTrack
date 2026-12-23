import 'package:supabase_flutter/supabase_flutter.dart';

typedef NutritionGoalRow = Map<String, dynamic>;

enum NutritionGoalsGatewayFailure {
  permissionDenied,
  invalidData,
  unavailable,
  conflict,
}

class NutritionGoalsGatewayException implements Exception {
  const NutritionGoalsGatewayException(this.kind);
  final NutritionGoalsGatewayFailure kind;
}

abstract interface class NutritionGoalsGateway {
  String? get authenticatedUserId;
  Future<NutritionGoalRow?> selectOwned(String userId);
  Future<NutritionGoalRow> insertOwned(String userId, NutritionGoalRow values);
  Future<NutritionGoalRow?> updateOwned(
    String userId,
    NutritionGoalRow values, {
    required DateTime expectedUpdatedAt,
  });
}

class SupabaseNutritionGoalsGateway implements NutritionGoalsGateway {
  const SupabaseNutritionGoalsGateway(this._client);
  final SupabaseClient _client;

  @override
  String? get authenticatedUserId => _client.auth.currentUser?.id;

  void _requireOwner(String userId) {
    if (authenticatedUserId?.toLowerCase() != userId.toLowerCase()) {
      throw const NutritionGoalsGatewayException(
        NutritionGoalsGatewayFailure.permissionDenied,
      );
    }
  }

  @override
  Future<NutritionGoalRow?> selectOwned(String userId) => _guard(() async {
    _requireOwner(userId);
    return await _client
        .from('nutrition_daily_goals')
        .select()
        .eq('user_id', userId)
        .maybeSingle();
  });

  @override
  Future<NutritionGoalRow> insertOwned(
    String userId,
    NutritionGoalRow values,
  ) => _guard(() async {
    _requireOwner(userId);
    return await _client
        .from('nutrition_daily_goals')
        .insert({...values, 'user_id': userId})
        .select()
        .single();
  });

  @override
  Future<NutritionGoalRow?> updateOwned(
    String userId,
    NutritionGoalRow values, {
    required DateTime expectedUpdatedAt,
  }) => _guard(() async {
    _requireOwner(userId);
    return await _client
        .from('nutrition_daily_goals')
        .update(values)
        .eq('user_id', userId)
        .eq('updated_at', expectedUpdatedAt.toUtc().toIso8601String())
        .select()
        .maybeSingle();
  });

  Future<T> _guard<T>(Future<T> Function() operation) async {
    try {
      return await operation();
    } on NutritionGoalsGatewayException {
      rethrow;
    } on PostgrestException catch (error) {
      throw _map(error);
    } on Object {
      throw const NutritionGoalsGatewayException(
        NutritionGoalsGatewayFailure.unavailable,
      );
    }
  }

  NutritionGoalsGatewayException _map(PostgrestException error) {
    if (error.code == '23505') {
      return const NutritionGoalsGatewayException(
        NutritionGoalsGatewayFailure.conflict,
      );
    }
    if (error.code == '42501') {
      return const NutritionGoalsGatewayException(
        NutritionGoalsGatewayFailure.permissionDenied,
      );
    }
    if (error.code?.startsWith('22') == true ||
        error.code?.startsWith('23') == true) {
      return const NutritionGoalsGatewayException(
        NutritionGoalsGatewayFailure.invalidData,
      );
    }
    return const NutritionGoalsGatewayException(
      NutritionGoalsGatewayFailure.unavailable,
    );
  }
}
