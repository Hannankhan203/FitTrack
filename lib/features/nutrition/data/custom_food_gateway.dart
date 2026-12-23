import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/custom_food_repository.dart';

typedef CustomFoodRow = Map<String, dynamic>;

abstract interface class CustomFoodGateway {
  String? get authenticatedUserId;
  Future<List<CustomFoodRow>> selectOwnedPage(
    String ownerId, {
    required int offset,
    required int limit,
  });
  Future<CustomFoodRow> insertOwned(String ownerId, CustomFoodRow values);
  Future<CustomFoodRow?> updateOwned(
    String ownerId,
    String id,
    CustomFoodRow values, {
    DateTime? expectedUpdatedAt,
  });
  Future<bool> deleteOwned(
    String ownerId,
    String id, {
    DateTime? expectedUpdatedAt,
  });
}

class CustomFoodGatewayException implements Exception {
  const CustomFoodGatewayException(this.kind);
  final CustomFoodFailureKind kind;
}

class SupabaseCustomFoodGateway implements CustomFoodGateway {
  const SupabaseCustomFoodGateway(this._client);
  final SupabaseClient _client;
  @override
  String? get authenticatedUserId => _client.auth.currentUser?.id;
  void _check(String owner) {
    if (authenticatedUserId?.toLowerCase() != owner.toLowerCase()) {
      throw const CustomFoodGatewayException(
        CustomFoodFailureKind.permissionDenied,
      );
    }
  }

  @override
  Future<List<CustomFoodRow>> selectOwnedPage(
    String ownerId, {
    required int offset,
    required int limit,
  }) => _guard(() async {
    _check(ownerId);
    if (offset < 0 || limit < 1 || limit > 100) {
      throw const CustomFoodGatewayException(CustomFoodFailureKind.invalidData);
    }
    final rows = await _client
        .from('food_items')
        .select()
        .eq('owner_user_id', ownerId)
        .eq('is_built_in', false)
        .order('english_name')
        .order('food_id')
        .range(offset, offset + limit - 1);
    return rows.map((row) => Map<String, dynamic>.from(row)).toList();
  });
  @override
  Future<CustomFoodRow> insertOwned(String ownerId, CustomFoodRow values) =>
      _guard(() async {
        _check(ownerId);
        final row = await _client
            .from('food_items')
            .insert({...values, 'owner_user_id': ownerId, 'is_built_in': false})
            .select()
            .single();
        return Map<String, dynamic>.from(row);
      });
  @override
  Future<CustomFoodRow?> updateOwned(
    String ownerId,
    String id,
    CustomFoodRow values, {
    DateTime? expectedUpdatedAt,
  }) => _guard(() async {
    _check(ownerId);
    var query = _client
        .from('food_items')
        .update(values)
        .eq('owner_user_id', ownerId)
        .eq('food_id', id)
        .eq('is_built_in', false);
    if (expectedUpdatedAt != null) {
      query = query.eq(
        'updated_at',
        expectedUpdatedAt.toUtc().toIso8601String(),
      );
    }
    final row = await query.select().maybeSingle();
    return row == null ? null : Map<String, dynamic>.from(row);
  });
  @override
  Future<bool> deleteOwned(
    String ownerId,
    String id, {
    DateTime? expectedUpdatedAt,
  }) => _guard(() async {
    _check(ownerId);
    var query = _client
        .from('food_items')
        .delete()
        .eq('owner_user_id', ownerId)
        .eq('food_id', id)
        .eq('is_built_in', false);
    if (expectedUpdatedAt != null) {
      query = query.eq(
        'updated_at',
        expectedUpdatedAt.toUtc().toIso8601String(),
      );
    }
    return (await query.select('food_id')).isNotEmpty;
  });

  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on CustomFoodGatewayException {
      rethrow;
    } on PostgrestException catch (error) {
      if (error.code == '42501') {
        throw const CustomFoodGatewayException(
          CustomFoodFailureKind.permissionDenied,
        );
      }
      if (error.code == '23505') {
        throw const CustomFoodGatewayException(CustomFoodFailureKind.conflict);
      }
      if (error.code?.startsWith('22') == true ||
          error.code?.startsWith('23') == true) {
        throw const CustomFoodGatewayException(
          CustomFoodFailureKind.invalidData,
        );
      }
      throw const CustomFoodGatewayException(CustomFoodFailureKind.unavailable);
    } on Object {
      throw const CustomFoodGatewayException(CustomFoodFailureKind.unavailable);
    }
  }
}
