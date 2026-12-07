import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../features/auth/data/supabase_auth_repository.dart';
import '../features/auth/presentation/auth_repository_scope.dart';
import 'presentation/app_shell.dart';
import 'app_config.dart';

/// Root widget that configures FitTrack's global Material experience.
class FitTrackApp extends StatelessWidget {
  const FitTrackApp({this.authRepository, super.key});

  final SupabaseAuthRepository? authRepository;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: AppConfig.appName,
    debugShowCheckedModeBanner: false,
    theme: AppTheme.light,
    darkTheme: AppTheme.dark,
    themeMode: ThemeMode.system,
    home: AuthRepositoryScope(
      repository: authRepository,
      child: const AppShell(),
    ),
  );
}
