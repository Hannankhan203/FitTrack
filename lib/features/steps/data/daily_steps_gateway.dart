import 'package:supabase_flutter/supabase_flutter.dart';

typedef DailyStepsDataRow = Map<String, dynamic>;

enum DailyStepsGatewayFailureKind {
  permissionDenied,
  notFound,
  invalidData,
  conflict,
  unavailable,
}

class DailyStepsGatewayException implements Exception {
  const DailyStepsGatewayException(this.kind);
  final DailyStepsGatewayFailureKind kind;
}

abstract interface class DailyStepsGateway {
  String? get authenticatedUserId;
  Future<DailyStepsDataRow?> selectDate(String ownerId, String date);
  Future<DailyStepsDataRow> insertRecord(
    String ownerId,
    DailyStepsDataRow values,
  );
  Future<DailyStepsDataRow?> updateRecord(
    String ownerId,
    String id,
    DailyStepsDataRow values, {
    DateTime? expectedUpdatedAt,
  });
  Future<bool> deleteRecord(
    String ownerId,
    String id, {
    DateTime? expectedUpdatedAt,
  });
  Future<List<DailyStepsDataRow>> selectRange(
    String ownerId, {
    required String from,
    required String through,
    String? beforeDate,
    required int limit,
  });
  Future<DailyStepsDataRow?> selectGoal(String ownerId);
  Future<DailyStepsDataRow> saveGoal(String ownerId, DailyStepsDataRow values);
}

abstract interface class DailyStepGoalHistoryGateway
    implements DailyStepsGateway {
  Future<List<DailyStepsDataRow>> selectGoalHistory(
    String ownerId, {
    String? through,
  });
  Future<DailyStepsDataRow> upsertGoalHistory(
    String ownerId,
    DailyStepsDataRow values,
  );
}

class SupabaseDailyStepsGateway implements DailyStepGoalHistoryGateway {
  const SupabaseDailyStepsGateway(this._client);
  final SupabaseClient _client;

  @override
  String? get authenticatedUserId => _client.auth.currentUser?.id;

  void _requireUser(String ownerId) {
    if (authenticatedUserId?.toLowerCase() != ownerId.toLowerCase()) {
      throw const DailyStepsGatewayException(
        DailyStepsGatewayFailureKind.permissionDenied,
      );
    }
  }

  @override
  Future<DailyStepsDataRow?> selectDate(String ownerId, String date) async =>
      _guard(() async {
        _requireUser(ownerId);
        final row = await _client
            .from('daily_step_records')
            .select()
            .eq('owner_user_id', ownerId)
            .eq('record_date', date)
            .maybeSingle();
        return row == null ? null : Map<String, dynamic>.from(row);
      });

  @override
  Future<DailyStepsDataRow> insertRecord(
    String ownerId,
    DailyStepsDataRow values,
  ) async => _guard(() async {
    _requireUser(ownerId);
    final row = await _client
        .from('daily_step_records')
        .insert({...values, 'owner_user_id': ownerId})
        .select()
        .single();
    return Map<String, dynamic>.from(row);
  });

  @override
  Future<DailyStepsDataRow?> updateRecord(
    String ownerId,
    String id,
    DailyStepsDataRow values, {
    DateTime? expectedUpdatedAt,
  }) async => _guard(() async {
    _requireUser(ownerId);
    var query = _client
        .from('daily_step_records')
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
  Future<bool> deleteRecord(
    String ownerId,
    String id, {
    DateTime? expectedUpdatedAt,
  }) async => _guard(() async {
    _requireUser(ownerId);
    var query = _client
        .from('daily_step_records')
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

  @override
  Future<List<DailyStepsDataRow>> selectRange(
    String ownerId, {
    required String from,
    required String through,
    String? beforeDate,
    required int limit,
  }) async => _guard(() async {
    _requireUser(ownerId);
    var query = _client
        .from('daily_step_records')
        .select()
        .eq('owner_user_id', ownerId)
        .gte('record_date', from)
        .lte('record_date', through);
    if (beforeDate != null) query = query.lt('record_date', beforeDate);
    final rows = await query
        .order('record_date', ascending: false)
        .order('id', ascending: false)
        .limit(limit);
    return rows.map((row) => Map<String, dynamic>.from(row)).toList();
  });

  @override
  Future<DailyStepsDataRow?> selectGoal(String ownerId) async =>
      _guard(() async {
        _requireUser(ownerId);
        final row = await _client
            .from('daily_step_goals')
            .select()
            .eq('user_id', ownerId)
            .maybeSingle();
        return row == null ? null : Map<String, dynamic>.from(row);
      });

  @override
  Future<DailyStepsDataRow> saveGoal(
    String ownerId,
    DailyStepsDataRow values,
  ) async => _guard(() async {
    _requireUser(ownerId);
    final row = await _client
        .from('daily_step_goals')
        .upsert({...values, 'user_id': ownerId}, onConflict: 'user_id')
        .select()
        .single();
    return Map<String, dynamic>.from(row);
  });

  @override
  Future<List<DailyStepsDataRow>> selectGoalHistory(
    String ownerId, {
    String? through,
  }) async => _guard(() async {
    _requireUser(ownerId);
    var query = _client
        .from('daily_step_goal_history')
        .select()
        .eq('owner_user_id', ownerId);
    if (through != null) {
      query = query.lte('effective_date', through);
    }
    final rows = await query
        .order('effective_date', ascending: true)
        .order('id', ascending: true);
    return rows.map((row) => Map<String, dynamic>.from(row)).toList();
  });

  @override
  Future<DailyStepsDataRow> upsertGoalHistory(
    String ownerId,
    DailyStepsDataRow values,
  ) async => _guard(() async {
    _requireUser(ownerId);
    final row = await _client
        .from('daily_step_goal_history')
        .upsert({
          ...values,
          'owner_user_id': ownerId,
        }, onConflict: 'owner_user_id,effective_date')
        .select()
        .single();
    return Map<String, dynamic>.from(row);
  });

  Future<T> _guard<T>(Future<T> Function() operation) async {
    try {
      return await operation();
    } on DailyStepsGatewayException {
      rethrow;
    } on PostgrestException catch (error) {
      if (error.code == '42501') {
        throw const DailyStepsGatewayException(
          DailyStepsGatewayFailureKind.permissionDenied,
        );
      }
      if (error.code == '23505') {
        throw const DailyStepsGatewayException(
          DailyStepsGatewayFailureKind.conflict,
        );
      }
      if (error.code == '23503') {
        throw const DailyStepsGatewayException(
          DailyStepsGatewayFailureKind.notFound,
        );
      }
      if (error.code?.startsWith('22') == true ||
          error.code?.startsWith('23') == true) {
        throw const DailyStepsGatewayException(
          DailyStepsGatewayFailureKind.invalidData,
        );
      }
      throw const DailyStepsGatewayException(
        DailyStepsGatewayFailureKind.unavailable,
      );
    } on Object {
      throw const DailyStepsGatewayException(
        DailyStepsGatewayFailureKind.unavailable,
      );
    }
  }
}
