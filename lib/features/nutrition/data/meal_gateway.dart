import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/meal_repository.dart';

typedef MealDataRow = Map<String, dynamic>;

abstract interface class MealGateway {
  String? get authenticatedUserId;
  Future<MealDataRow> insert(String ownerId, MealDataRow values);
  Future<List<MealDataRow>> selectDate(
    String ownerId,
    String date, {
    String? mealType,
    required int limit,
  });
  Future<List<MealDataRow>> selectHistory(
    String ownerId, {
    required String from,
    required String through,
    String? mealType,
    String? beforeDate,
    String? beforeCreatedAt,
    String? beforeId,
    required int limit,
  });
  Future<MealDataRow?> update(
    String ownerId,
    String id,
    MealDataRow values, {
    DateTime? expectedUpdatedAt,
  });
  Future<bool> delete(String ownerId, String id, {DateTime? expectedUpdatedAt});
}

class MealGatewayException implements Exception {
  const MealGatewayException(this.kind);
  final MealRepositoryFailureKind kind;
}

class SupabaseMealGateway implements MealGateway {
  const SupabaseMealGateway(this._client);
  final SupabaseClient _client;
  @override
  String? get authenticatedUserId => _client.auth.currentUser?.id;
  void _checkOwner(String owner) {
    if (authenticatedUserId?.toLowerCase() != owner.toLowerCase()) {
      throw const MealGatewayException(
        MealRepositoryFailureKind.permissionDenied,
      );
    }
  }

  @override
  Future<MealDataRow> insert(String ownerId, MealDataRow values) =>
      _guard(() async {
        _checkOwner(ownerId);
        final row = await _client
            .from('meal_entries')
            .insert({...values, 'owner_user_id': ownerId})
            .select()
            .single();
        return Map<String, dynamic>.from(row);
      });

  @override
  Future<List<MealDataRow>> selectDate(
    String ownerId,
    String date, {
    String? mealType,
    required int limit,
  }) => _guard(() async {
    _checkOwner(ownerId);
    var query = _client
        .from('meal_entries')
        .select()
        .eq('owner_user_id', ownerId)
        .eq('calendar_date', date);
    if (mealType != null) query = query.eq('meal_type', mealType);
    final rows = await query
        .order('created_at', ascending: true)
        .order('id')
        .limit(limit);
    return rows.map((row) => Map<String, dynamic>.from(row)).toList();
  });

  @override
  Future<List<MealDataRow>> selectHistory(
    String ownerId, {
    required String from,
    required String through,
    String? mealType,
    String? beforeDate,
    String? beforeCreatedAt,
    String? beforeId,
    required int limit,
  }) => _guard(() async {
    _checkOwner(ownerId);
    var query = _client
        .from('meal_entries')
        .select()
        .eq('owner_user_id', ownerId)
        .gte('calendar_date', from)
        .lte('calendar_date', through);
    if (mealType != null) query = query.eq('meal_type', mealType);
    // Apply a lexicographic descending cursor on date, creation time, and ID.
    if (beforeDate != null && beforeCreatedAt != null && beforeId != null) {
      query = query.or(
        'calendar_date.lt.$beforeDate,'
        'and(calendar_date.eq.$beforeDate,created_at.lt.$beforeCreatedAt),'
        'and(calendar_date.eq.$beforeDate,created_at.eq.$beforeCreatedAt,id.lt.$beforeId)',
      );
    }
    final rows = await query
        .order('calendar_date', ascending: false)
        .order('created_at', ascending: false)
        .order('id', ascending: false)
        .limit(limit);
    var mapped = rows.map((row) => Map<String, dynamic>.from(row)).toList();
    return mapped;
  });

  @override
  Future<MealDataRow?> update(
    String ownerId,
    String id,
    MealDataRow values, {
    DateTime? expectedUpdatedAt,
  }) => _guard(() async {
    _checkOwner(ownerId);
    var query = _client
        .from('meal_entries')
        .update(values)
        .eq('owner_user_id', ownerId)
        .eq('id', id);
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
  Future<bool> delete(
    String ownerId,
    String id, {
    DateTime? expectedUpdatedAt,
  }) => _guard(() async {
    _checkOwner(ownerId);
    var query = _client
        .from('meal_entries')
        .delete()
        .eq('owner_user_id', ownerId)
        .eq('id', id);
    if (expectedUpdatedAt != null) {
      query = query.eq(
        'updated_at',
        expectedUpdatedAt.toUtc().toIso8601String(),
      );
    }
    return (await query.select('id')).isNotEmpty;
  });

  Future<T> _guard<T>(Future<T> Function() operation) async {
    try {
      return await operation();
    } on MealGatewayException {
      rethrow;
    } on PostgrestException catch (error) {
      if (error.code == '42501') {
        throw const MealGatewayException(
          MealRepositoryFailureKind.permissionDenied,
        );
      }
      if (error.code == '23505') {
        throw const MealGatewayException(MealRepositoryFailureKind.conflict);
      }
      if (error.code?.startsWith('22') == true ||
          error.code?.startsWith('23') == true) {
        throw const MealGatewayException(MealRepositoryFailureKind.invalidData);
      }
      throw const MealGatewayException(MealRepositoryFailureKind.unavailable);
    } on Object {
      throw const MealGatewayException(MealRepositoryFailureKind.unavailable);
    }
  }
}
