import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import 'presentation/app_shell.dart';
import 'app_config.dart';

/// Root widget that configures FitTrack's global Material experience.
class FitTrackApp extends StatelessWidget {
  const FitTrackApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: AppConfig.appName,
    debugShowCheckedModeBanner: false,
    theme: AppTheme.light,
    darkTheme: AppTheme.dark,
    themeMode: ThemeMode.system,
    home: const AppShell(),
  );
}
