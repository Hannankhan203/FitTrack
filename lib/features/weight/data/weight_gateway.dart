import 'package:supabase_flutter/supabase_flutter.dart';

typedef WeightDataRow = Map<String, dynamic>;

enum WeightGatewayFailureKind {
  permissionDenied,
  notFound,
  invalidData,
  conflict,
  unavailable,
}

class WeightGatewayException implements Exception {
  const WeightGatewayException(this.kind);
  final WeightGatewayFailureKind kind;
}

abstract interface class WeightGateway {
  String? get authenticatedUserId;
  Future<WeightDataRow> insertRecord(String ownerId, WeightDataRow values);
  Future<WeightDataRow?> selectRecord(String ownerId, String id);
  Future<WeightDataRow?> updateRecord(
    String ownerId,
    String id,
    WeightDataRow values, {
    required DateTime expectedUpdatedAt,
  });
  Future<bool> deleteRecord(
    String ownerId,
    String id, {
    required DateTime expectedUpdatedAt,
  });
  Future<List<WeightDataRow>> selectHistory(
    String ownerId, {
    String? from,
    String? through,
    String? beforeDate,
    String? beforeId,
    required int limit,
  });
  Future<WeightDataRow?> selectLatest(String ownerId);
  Future<WeightDataRow?> selectGoal(String ownerId);
  Future<WeightDataRow> insertGoal(String ownerId, WeightDataRow values);
  Future<WeightDataRow?> updateGoal(
    String ownerId,
    String id,
    WeightDataRow values, {
    required DateTime expectedUpdatedAt,
  });
}

/// Supabase adapter whose every operation rechecks the active authenticated
/// user and includes an explicit owner predicate.
class SupabaseWeightGateway implements WeightGateway {
  const SupabaseWeightGateway(this._client);
  final SupabaseClient _client;

  @override
  String? get authenticatedUserId => _client.auth.currentUser?.id;

  void _requireOwner(String ownerId) {
    if (authenticatedUserId?.toLowerCase() != ownerId.toLowerCase()) {
      throw const WeightGatewayException(
        WeightGatewayFailureKind.permissionDenied,
      );
    }
  }

  @override
  Future<WeightDataRow> insertRecord(String ownerId, WeightDataRow values) =>
      _guard(() async {
        _requireOwner(ownerId);
        final row = await _client
            .from('weight_records')
            .insert({...values, 'owner_user_id': ownerId})
            .select()
            .single();
        return Map<String, dynamic>.from(row);
      });

  @override
  Future<WeightDataRow?> selectRecord(String ownerId, String id) =>
      _guard(() async {
        _requireOwner(ownerId);
        final row = await _client
            .from('weight_records')
            .select()
            .eq('owner_user_id', ownerId)
            .eq('id', id)
            .maybeSingle();
        return row == null ? null : Map<String, dynamic>.from(row);
      });

  @override
  Future<WeightDataRow?> updateRecord(
    String ownerId,
    String id,
    WeightDataRow values, {
    required DateTime expectedUpdatedAt,
  }) => _guard(() async {
    _requireOwner(ownerId);
    final row = await _client
        .from('weight_records')
        .update(values)
        .eq('owner_user_id', ownerId)
        .eq('id', id)
        .eq('updated_at', expectedUpdatedAt.toUtc().toIso8601String())
        .select()
        .maybeSingle();
    return row == null ? null : Map<String, dynamic>.from(row);
  });

  @override
  Future<bool> deleteRecord(
    String ownerId,
    String id, {
    required DateTime expectedUpdatedAt,
  }) => _guard(() async {
    _requireOwner(ownerId);
    final rows = await _client
        .from('weight_records')
        .delete()
        .eq('owner_user_id', ownerId)
        .eq('id', id)
        .eq('updated_at', expectedUpdatedAt.toUtc().toIso8601String())
        .select('id');
    return rows.isNotEmpty;
  });

  @override
  Future<List<WeightDataRow>> selectHistory(
    String ownerId, {
    String? from,
    String? through,
    String? beforeDate,
    String? beforeId,
    required int limit,
  }) => _guard(() async {
    _requireOwner(ownerId);
    var query = _client
        .from('weight_records')
        .select()
        .eq('owner_user_id', ownerId);
    if (from != null) query = query.gte('measured_on', from);
    if (through != null) query = query.lte('measured_on', through);
    if (beforeDate != null && beforeId != null) {
      query = query.or(
        'measured_on.lt.$beforeDate,and(measured_on.eq.$beforeDate,id.lt.$beforeId)',
      );
    }
    final rows = await query
        .order('measured_on', ascending: false)
        .order('id', ascending: false)
        .limit(limit);
    return rows.map((row) => Map<String, dynamic>.from(row)).toList();
  });

  @override
  Future<WeightDataRow?> selectLatest(String ownerId) => _guard(() async {
    _requireOwner(ownerId);
    final row = await _client
        .from('weight_records')
        .select()
        .eq('owner_user_id', ownerId)
        .order('measured_on', ascending: false)
        .order('id', ascending: false)
        .limit(1)
        .maybeSingle();
    return row == null ? null : Map<String, dynamic>.from(row);
  });

  @override
  Future<WeightDataRow?> selectGoal(String ownerId) => _guard(() async {
    _requireOwner(ownerId);
    final row = await _client
        .from('weight_goals')
        .select()
        .eq('owner_user_id', ownerId)
        .maybeSingle();
    return row == null ? null : Map<String, dynamic>.from(row);
  });

  @override
  Future<WeightDataRow> insertGoal(String ownerId, WeightDataRow values) =>
      _guard(() async {
        _requireOwner(ownerId);
        final row = await _client
            .from('weight_goals')
            .insert({...values, 'owner_user_id': ownerId})
            .select()
            .single();
        return Map<String, dynamic>.from(row);
      });

  @override
  Future<WeightDataRow?> updateGoal(
    String ownerId,
    String id,
    WeightDataRow values, {
    required DateTime expectedUpdatedAt,
  }) => _guard(() async {
    _requireOwner(ownerId);
    final row = await _client
        .from('weight_goals')
        .update(values)
        .eq('owner_user_id', ownerId)
        .eq('id', id)
        .eq('updated_at', expectedUpdatedAt.toUtc().toIso8601String())
        .select()
        .maybeSingle();
    return row == null ? null : Map<String, dynamic>.from(row);
  });

  Future<T> _guard<T>(Future<T> Function() operation) async {
    try {
      return await operation();
    } on WeightGatewayException {
      rethrow;
    } on PostgrestException catch (error) {
      if (error.code == '42501') {
        throw const WeightGatewayException(
          WeightGatewayFailureKind.permissionDenied,
        );
      }
      if (error.code == '23505') {
        throw const WeightGatewayException(WeightGatewayFailureKind.conflict);
      }
      if (error.code == '23503') {
        throw const WeightGatewayException(WeightGatewayFailureKind.notFound);
      }
      if (error.code?.startsWith('22') == true ||
          error.code?.startsWith('23') == true) {
        throw const WeightGatewayException(
          WeightGatewayFailureKind.invalidData,
        );
      }
      throw const WeightGatewayException(WeightGatewayFailureKind.unavailable);
    } on Object {
      throw const WeightGatewayException(WeightGatewayFailureKind.unavailable);
    }
  }
}
