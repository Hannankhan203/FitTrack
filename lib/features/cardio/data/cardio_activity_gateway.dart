import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/cardio_activity.dart';

typedef CardioDataRow = Map<String, dynamic>;

enum CardioGatewayFailureKind {
  permissionDenied,
  notFound,
  invalidData,
  conflict,
  unavailable,
}

class CardioGatewayException implements Exception {
  const CardioGatewayException(this.kind);
  final CardioGatewayFailureKind kind;
}

abstract interface class CardioActivityGateway {
  String? get authenticatedUserId;

  Future<CardioDataRow> insertOwned(String ownerId, CardioDataRow values);
  Future<CardioDataRow?> selectOwned(String ownerId, String id);
  Future<CardioDataRow?> updateOwned(
    String ownerId,
    String id,
    CardioDataRow values,
  );
  Future<bool> deleteOwned(String ownerId, String id);
  Future<CardioDataRow> aggregateOwned(
    String ownerId, {
    DateTime? from,
    DateTime? through,
  });
  Future<List<CardioDataRow>> selectPage(
    String ownerId, {
    CardioActivityType? activityType,
    DateTime? from,
    DateTime? through,
    DateTime? before,
    String? beforeId,
    required int limit,
  });
}

/// Supabase adapter. Each read includes an explicit owner filter; writes also
/// verify the current session before relying on database RLS.
class SupabaseCardioActivityGateway implements CardioActivityGateway {
  const SupabaseCardioActivityGateway(this._client);
  final SupabaseClient _client;

  @override
  String? get authenticatedUserId => _client.auth.currentUser?.id;

  void _requireUser(String ownerId) {
    if (authenticatedUserId != ownerId) {
      throw const CardioGatewayException(
        CardioGatewayFailureKind.permissionDenied,
      );
    }
  }

  @override
  Future<CardioDataRow> insertOwned(
    String ownerId,
    CardioDataRow values,
  ) async => _guard(() async {
    _requireUser(ownerId);
    final row = await _client
        .from('cardio_activities')
        .insert({...values, 'owner_user_id': ownerId})
        .select()
        .single();
    return Map<String, dynamic>.from(row);
  });

  @override
  Future<CardioDataRow?> selectOwned(String ownerId, String id) async =>
      _guard(() async {
        _requireUser(ownerId);
        final row = await _client
            .from('cardio_activities')
            .select()
            .eq('owner_user_id', ownerId)
            .eq('id', id)
            .maybeSingle();
        return row == null ? null : Map<String, dynamic>.from(row);
      });

  @override
  Future<CardioDataRow?> updateOwned(
    String ownerId,
    String id,
    CardioDataRow values,
  ) async => _guard(() async {
    _requireUser(ownerId);
    final row = await _client
        .from('cardio_activities')
        .update(values)
        .eq('owner_user_id', ownerId)
        .eq('id', id)
        .select()
        .maybeSingle();
    return row == null ? null : Map<String, dynamic>.from(row);
  });

  @override
  Future<bool> deleteOwned(String ownerId, String id) async => _guard(() async {
    _requireUser(ownerId);
    return (await _client
            .from('cardio_activities')
            .delete()
            .eq('owner_user_id', ownerId)
            .eq('id', id)
            .select('id'))
        .isNotEmpty;
  });

  @override
  Future<CardioDataRow> aggregateOwned(
    String ownerId, {
    DateTime? from,
    DateTime? through,
  }) async => _guard(() async {
    _requireUser(ownerId);
    final result = await _client.rpc(
      'fittrack_cardio_analytics',
      params: {
        'p_from': from?.toUtc().toIso8601String(),
        'p_through': through?.toUtc().toIso8601String(),
      },
    );
    if (result is! Map) {
      throw const CardioGatewayException(CardioGatewayFailureKind.invalidData);
    }
    return Map<String, dynamic>.from(result);
  });

  @override
  Future<List<CardioDataRow>> selectPage(
    String ownerId, {
    CardioActivityType? activityType,
    DateTime? from,
    DateTime? through,
    DateTime? before,
    String? beforeId,
    required int limit,
  }) async => _guard(() async {
    _requireUser(ownerId);
    var query = _client
        .from('cardio_activities')
        .select()
        .eq('owner_user_id', ownerId);
    if (activityType != null) {
      query = query.eq('activity_type_id', activityType.id);
    }
    if (from != null) {
      query = query.gte('activity_at', from.toUtc().toIso8601String());
    }
    if (through != null) {
      query = query.lt('activity_at', through.toUtc().toIso8601String());
    }
    if (before != null && beforeId != null) {
      final timestamp = before.toUtc().toIso8601String();
      query = query.or(
        'activity_at.lt.$timestamp,and(activity_at.eq.$timestamp,id.lt.$beforeId)',
      );
    }
    return await query
        .order('activity_at', ascending: false)
        .order('id', ascending: false)
        .limit(limit);
  });

  Future<T> _guard<T>(Future<T> Function() operation) async {
    try {
      return await operation();
    } on CardioGatewayException {
      rethrow;
    } on PostgrestException catch (error) {
      if (error.code == '42501') {
        throw const CardioGatewayException(
          CardioGatewayFailureKind.permissionDenied,
        );
      }
      if (error.code == '23505') {
        throw const CardioGatewayException(CardioGatewayFailureKind.conflict);
      }
      if (error.code == '23503') {
        throw const CardioGatewayException(CardioGatewayFailureKind.notFound);
      }
      if (error.code?.startsWith('22') == true ||
          error.code?.startsWith('23') == true) {
        throw const CardioGatewayException(
          CardioGatewayFailureKind.invalidData,
        );
      }
      throw const CardioGatewayException(CardioGatewayFailureKind.unavailable);
    } on Exception {
      throw const CardioGatewayException(CardioGatewayFailureKind.unavailable);
    }
  }
}
