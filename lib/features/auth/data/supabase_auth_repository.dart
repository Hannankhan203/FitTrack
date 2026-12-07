import 'package:supabase_flutter/supabase_flutter.dart';

/// Supabase-backed authentication boundary for approved auth use cases.
///
/// UI code receives this dependency through injection instead of reading the
/// global Supabase singleton. User-facing operations are added with their
/// approved flows.
class SupabaseAuthRepository {
  SupabaseAuthRepository(SupabaseClient client) : _authClient = client.auth;

  final GoTrueClient _authClient;

  /// The SDK auth surface for composition into future auth use cases.
  GoTrueClient get authClient => _authClient;
}
