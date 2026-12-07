import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'app/fit_track_app.dart';
import 'core/config/supabase_config.dart';
import 'core/errors/app_error_handler.dart';
import 'core/services/supabase_initializer.dart';
import 'features/auth/data/supabase_auth_repository.dart';

/// Starts FitTrack after installing the application's top-level error hooks.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  AppErrorHandler.install();

  final config = SupabaseConfig.fromEnvironment();
  final startup = await const SupabaseInitializer().initialize(config);
  final authRepository = switch (startup) {
    SupabaseInitializationSuccess(:final client) => SupabaseAuthRepository(
      client,
    ),
    SupabaseInitializationUnavailable(:final error) => _reportUnavailable(
      error,
    ),
  };

  runApp(
    FitTrackApp(
      authRepository: authRepository,
      recoveryRedirectUri: config.authRedirectUri,
    ),
  );
}

SupabaseAuthRepository? _reportUnavailable(Exception error) {
  if (kDebugMode) debugPrint('FitTrack startup: $error');
  return null;
}
