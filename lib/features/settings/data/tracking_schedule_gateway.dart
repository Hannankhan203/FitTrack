import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

typedef TrackingScheduleDataRow = Map<String, dynamic>;

enum TrackingScheduleGatewayFailureKind {
  permissionDenied,
  invalidData,
  conflict,
  unavailable,
}

class TrackingScheduleGatewayException implements Exception {
  const TrackingScheduleGatewayException(this.kind);
  final TrackingScheduleGatewayFailureKind kind;
}

abstract interface class TrackingScheduleGateway {
  String? get authenticatedUserId;
  Stream<String?> get authenticatedUserChanges;

  Future<List<TrackingScheduleDataRow>> selectHistory(String ownerId);

  Future<TrackingScheduleDataRow> insertPreference(
    String ownerId,
    TrackingScheduleDataRow values,
  );
}

class SupabaseTrackingScheduleGateway implements TrackingScheduleGateway {
  const SupabaseTrackingScheduleGateway(this._client);

  static const _table = 'tracking_schedule_preferences';

  final SupabaseClient _client;

  @override
  String? get authenticatedUserId => _client.auth.currentUser?.id;

  @override
  Stream<String?> get authenticatedUserChanges => _client.auth.onAuthStateChange
      .map((event) => event.session?.user.id)
      .distinct();

  void _requireOwner(String ownerId) {
    if (authenticatedUserId?.toLowerCase() != ownerId.toLowerCase()) {
      throw const TrackingScheduleGatewayException(
        TrackingScheduleGatewayFailureKind.permissionDenied,
      );
    }
  }

  @override
  Future<List<TrackingScheduleDataRow>> selectHistory(String ownerId) =>
      _guard(() async {
        _requireOwner(ownerId);
        final rows = await _client
            .from(_table)
            .select()
            .eq('user_id', ownerId)
            .order('category')
            .order('effective_from');
        return rows.map((row) => Map<String, dynamic>.from(row)).toList();
      });

  @override
  Future<TrackingScheduleDataRow> insertPreference(
    String ownerId,
    TrackingScheduleDataRow values,
  ) => _guard(() async {
    _requireOwner(ownerId);
    final row = await _client
        .from(_table)
        .insert({...values, 'user_id': ownerId})
        .select()
        .single();
    return Map<String, dynamic>.from(row);
  });

  @visibleForTesting
  static TrackingScheduleGatewayFailureKind mapPostgrestCode(String? code) {
    if (code == '42501') {
      return TrackingScheduleGatewayFailureKind.permissionDenied;
    }
    if (code == '23505') {
      return TrackingScheduleGatewayFailureKind.conflict;
    }
    if (code == 'PGRST205' || code == '42P01') {
      return TrackingScheduleGatewayFailureKind.unavailable;
    }
    if (code?.startsWith('22') == true || code?.startsWith('23') == true) {
      return TrackingScheduleGatewayFailureKind.invalidData;
    }
    return TrackingScheduleGatewayFailureKind.unavailable;
  }

  @visibleForTesting
  Future<T> guardForTest<T>(Future<T> Function() action) => _guard(action);

  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on TrackingScheduleGatewayException {
      rethrow;
    } on PostgrestException catch (error) {
      throw TrackingScheduleGatewayException(mapPostgrestCode(error.code));
    } on Object {
      throw const TrackingScheduleGatewayException(
        TrackingScheduleGatewayFailureKind.unavailable,
      );
    }
  }
}
