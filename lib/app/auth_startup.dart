import '../features/auth/data/supabase_auth_repository.dart';
import '../features/auth/domain/auth_repository.dart';
import '../core/services/supabase_initializer.dart';

/// Selects the app's real repository only after Supabase initialized cleanly.
AuthRepository? authRepositoryForStartup(
  SupabaseInitializationResult startup,
) => switch (startup) {
  SupabaseInitializationSuccess(:final client) => SupabaseAuthRepository(
    client,
  ),
  SupabaseInitializationUnavailable() => null,
};
