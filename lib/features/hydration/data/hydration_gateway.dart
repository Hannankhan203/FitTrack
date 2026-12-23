import 'package:supabase_flutter/supabase_flutter.dart';

typedef HydrationDataRow = Map<String, dynamic>;

enum HydrationGatewayFailureKind {
  permissionDenied,
  notFound,
  invalidData,
  conflict,
  unavailable,
}

class HydrationGatewayException implements Exception {
  const HydrationGatewayException(this.kind);
  final HydrationGatewayFailureKind kind;
}

abstract interface class HydrationGateway {
  String? get authenticatedUserId;
  Future<HydrationDataRow> insertEntry(String ownerId, HydrationDataRow values);
  Future<HydrationDataRow?> updateEntry(
    String ownerId,
    String id,
    HydrationDataRow values, {
    required DateTime expectedUpdatedAt,
  });
  Future<bool> deleteEntry(
    String ownerId,
    String id, {
    required DateTime expectedUpdatedAt,
  });
  Future<List<HydrationDataRow>> selectDate(String ownerId, String date);
  Future<List<HydrationDataRow>> selectHistory(
    String ownerId, {
    String? from,
    String? through,
    String? beforeDate,
    String? beforeId,
    required int limit,
  });
  Future<HydrationDataRow?> selectGoal(String ownerId);
  Future<HydrationDataRow> insertGoal(String ownerId, HydrationDataRow values);
  Future<HydrationDataRow?> updateGoal(
    String ownerId,
    HydrationDataRow values, {
    required DateTime expectedUpdatedAt,
  });
}

class SupabaseHydrationGateway implements HydrationGateway {
  const SupabaseHydrationGateway(this._client);
  final SupabaseClient _client;

  @override
  String? get authenticatedUserId => _client.auth.currentUser?.id;

  void _requireOwner(String ownerId) {
    if (authenticatedUserId?.toLowerCase() != ownerId.toLowerCase()) {
      throw const HydrationGatewayException(
        HydrationGatewayFailureKind.permissionDenied,
      );
    }
  }

  @override
  Future<HydrationDataRow> insertEntry(
    String ownerId,
    HydrationDataRow values,
  ) => _guard(() async {
    _requireOwner(ownerId);
    final row = await _client
        .from('hydration_entries')
        .insert({...values, 'user_id': ownerId})
        .select()
        .single();
    return Map<String, dynamic>.from(row);
  });

  @override
  Future<HydrationDataRow?> updateEntry(
    String ownerId,
    String id,
    HydrationDataRow values, {
    required DateTime expectedUpdatedAt,
  }) => _guard(() async {
    _requireOwner(ownerId);
    final row = await _client
        .from('hydration_entries')
        .update(values)
        .eq('user_id', ownerId)
        .eq('id', id)
        .eq('updated_at', expectedUpdatedAt.toUtc().toIso8601String())
        .select()
        .maybeSingle();
    return row == null ? null : Map<String, dynamic>.from(row);
  });

  @override
  Future<bool> deleteEntry(
    String ownerId,
    String id, {
    required DateTime expectedUpdatedAt,
  }) => _guard(() async {
    _requireOwner(ownerId);
    final rows = await _client
        .from('hydration_entries')
        .delete()
        .eq('user_id', ownerId)
        .eq('id', id)
        .eq('updated_at', expectedUpdatedAt.toUtc().toIso8601String())
        .select('id');
    return rows.isNotEmpty;
  });

  @override
  Future<List<HydrationDataRow>> selectDate(String ownerId, String date) =>
      _guard(() async {
        _requireOwner(ownerId);
        final rows = await _client
            .from('hydration_entries')
            .select()
            .eq('user_id', ownerId)
            .eq('consumed_date', date)
            .order('consumed_at')
            .order('id');
        return rows.map((row) => Map<String, dynamic>.from(row)).toList();
      });

  @override
  Future<List<HydrationDataRow>> selectHistory(
    String ownerId, {
    String? from,
    String? through,
    String? beforeDate,
    String? beforeId,
    required int limit,
  }) => _guard(() async {
    _requireOwner(ownerId);
    var query = _client
        .from('hydration_entries')
        .select()
        .eq('user_id', ownerId);
    if (from != null) query = query.gte('consumed_date', from);
    if (through != null) query = query.lte('consumed_date', through);
    if (beforeDate != null && beforeId != null) {
      query = query.or(
        'consumed_date.lt.$beforeDate,and(consumed_date.eq.$beforeDate,id.lt.$beforeId)',
      );
    }
    final rows = await query
        .order('consumed_date', ascending: false)
        .order('id', ascending: false)
        .limit(limit);
    return rows.map((row) => Map<String, dynamic>.from(row)).toList();
  });

  @override
  Future<HydrationDataRow?> selectGoal(String ownerId) => _guard(() async {
    _requireOwner(ownerId);
    final row = await _client
        .from('hydration_daily_goals')
        .select()
        .eq('user_id', ownerId)
        .maybeSingle();
    return row == null ? null : Map<String, dynamic>.from(row);
  });

  @override
  Future<HydrationDataRow> insertGoal(
    String ownerId,
    HydrationDataRow values,
  ) => _guard(() async {
    _requireOwner(ownerId);
    final row = await _client
        .from('hydration_daily_goals')
        .insert({...values, 'user_id': ownerId})
        .select()
        .single();
    return Map<String, dynamic>.from(row);
  });

  @override
  Future<HydrationDataRow?> updateGoal(
    String ownerId,
    HydrationDataRow values, {
    required DateTime expectedUpdatedAt,
  }) => _guard(() async {
    _requireOwner(ownerId);
    final row = await _client
        .from('hydration_daily_goals')
        .update(values)
        .eq('user_id', ownerId)
        .eq('updated_at', expectedUpdatedAt.toUtc().toIso8601String())
        .select()
        .maybeSingle();
    return row == null ? null : Map<String, dynamic>.from(row);
  });

  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on HydrationGatewayException {
      rethrow;
    } on PostgrestException catch (error) {
      if (error.code == '42501') {
        throw const HydrationGatewayException(
          HydrationGatewayFailureKind.permissionDenied,
        );
      }
      if (error.code == '23505') {
        throw const HydrationGatewayException(
          HydrationGatewayFailureKind.conflict,
        );
      }
      if (error.code == '23503') {
        throw const HydrationGatewayException(
          HydrationGatewayFailureKind.notFound,
        );
      }
      if (error.code?.startsWith('22') == true ||
          error.code?.startsWith('23') == true) {
        throw const HydrationGatewayException(
          HydrationGatewayFailureKind.invalidData,
        );
      }
      throw const HydrationGatewayException(
        HydrationGatewayFailureKind.unavailable,
      );
    } on Object {
      throw const HydrationGatewayException(
        HydrationGatewayFailureKind.unavailable,
      );
    }
  }
}
