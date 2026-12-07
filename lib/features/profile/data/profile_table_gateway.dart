import 'package:supabase_flutter/supabase_flutter.dart';

typedef ProfileDataRow = Map<String, dynamic>;

enum ProfileGatewayFailureKind { permissionDenied, invalidData, unavailable }

class ProfileGatewayException implements Exception {
  const ProfileGatewayException(this.kind);

  final ProfileGatewayFailureKind kind;
}

abstract interface class ProfileTableGateway {
  String? get authenticatedUserId;

  Future<ProfileDataRow?> selectOwned(String table, String userId);

  Future<ProfileDataRow> upsertOwned(
    String table,
    String userId,
    ProfileDataRow values,
  );
}

/// Supabase adapter that scopes every query to the current auth user.
class SupabaseProfileTableGateway implements ProfileTableGateway {
  const SupabaseProfileTableGateway(this._client);

  final SupabaseClient _client;

  @override
  String? get authenticatedUserId => _client.auth.currentUser?.id;

  @override
  Future<ProfileDataRow?> selectOwned(String table, String userId) async {
    try {
      return await _client
          .from(table)
          .select()
          .eq('user_id', userId)
          .maybeSingle();
    } on PostgrestException catch (error) {
      throw _mapPostgrestFailure(error);
    } on Exception {
      throw const ProfileGatewayException(
        ProfileGatewayFailureKind.unavailable,
      );
    }
  }

  @override
  Future<ProfileDataRow> upsertOwned(
    String table,
    String userId,
    ProfileDataRow values,
  ) async {
    try {
      return await _client
          .from(table)
          .upsert({...values, 'user_id': userId}, onConflict: 'user_id')
          .select()
          .single();
    } on PostgrestException catch (error) {
      throw _mapPostgrestFailure(error);
    } on Exception {
      throw const ProfileGatewayException(
        ProfileGatewayFailureKind.unavailable,
      );
    }
  }

  ProfileGatewayException _mapPostgrestFailure(PostgrestException error) {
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
