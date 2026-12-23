import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

typedef ProfileDataRow = Map<String, dynamic>;

enum ProfileGatewayFailureKind {
  permissionDenied,
  invalidData,
  unavailable,
  conflict,
}

class ProfileGatewayException implements Exception {
  const ProfileGatewayException(this.kind);

  final ProfileGatewayFailureKind kind;
}

abstract interface class ProfileTableGateway {
  String? get authenticatedUserId;

  Future<ProfileDataRow?> selectOwned(String table, String userId);

  Future<ProfileDataRow> saveOwned(
    String table,
    String userId,
    ProfileDataRow values, {
    DateTime? expectedUpdatedAt,
  });
}

/// Supabase adapter that scopes every query to the current auth user.
class SupabaseProfileTableGateway implements ProfileTableGateway {
  const SupabaseProfileTableGateway(this._client);

  final SupabaseClient _client;

  @override
  String? get authenticatedUserId => _client.auth.currentUser?.id;

  @visibleForTesting
  static bool isSameOwner(String? authUserId, String ownerId) =>
      authUserId != null &&
      authUserId.trim().toLowerCase() == ownerId.trim().toLowerCase();

  void _requireOwner(String userId) {
    if (!isSameOwner(authenticatedUserId, userId)) {
      throw const ProfileGatewayException(
        ProfileGatewayFailureKind.permissionDenied,
      );
    }
  }

  @override
  Future<ProfileDataRow?> selectOwned(String table, String userId) async {
    _requireOwner(userId);
    try {
      return await _client
          .from(table)
          .select()
          .eq('user_id', userId)
          .maybeSingle();
    } on ProfileGatewayException {
      rethrow;
    } on PostgrestException catch (error) {
      throw _mapPostgrestFailure(error);
    } on Object {
      throw const ProfileGatewayException(
        ProfileGatewayFailureKind.unavailable,
      );
    }
  }

  @override
  Future<ProfileDataRow> saveOwned(
    String table,
    String userId,
    ProfileDataRow values, {
    DateTime? expectedUpdatedAt,
  }) async {
    _requireOwner(userId);
    try {
      final updatedAt = expectedUpdatedAt?.toUtc().toIso8601String();
      if (updatedAt != null) {
        final row = await _client
            .from(table)
            .update(values)
            .eq('user_id', userId)
            .eq('updated_at', updatedAt)
            .select()
            .maybeSingle();
        if (row == null) {
          throw const ProfileGatewayException(
            ProfileGatewayFailureKind.conflict,
          );
        }
        return row;
      }
      return await _client
          .from(table)
          .insert({...values, 'user_id': userId})
          .select()
          .single();
    } on ProfileGatewayException {
      rethrow;
    } on PostgrestException catch (error) {
      throw _mapPostgrestFailure(error);
    } on Object {
      throw const ProfileGatewayException(
        ProfileGatewayFailureKind.unavailable,
      );
    }
  }

  ProfileGatewayException _mapPostgrestFailure(PostgrestException error) {
    if (error.code == '23505') {
      return const ProfileGatewayException(ProfileGatewayFailureKind.conflict);
    }
    if (error.code == '42501') {
      return const ProfileGatewayException(
        ProfileGatewayFailureKind.permissionDenied,
      );
    }
    if (error.code?.startsWith('22') == true ||
        error.code?.startsWith('23') == true) {
      return const ProfileGatewayException(
        ProfileGatewayFailureKind.invalidData,
      );
    }
    return const ProfileGatewayException(ProfileGatewayFailureKind.unavailable);
  }
}
