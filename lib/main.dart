import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'app/auth_startup.dart';
import 'app/fit_track_app.dart';
import 'core/config/supabase_config.dart';
import 'core/errors/app_error_handler.dart';
import 'core/errors/supabase_setup_error.dart';
import 'core/services/supabase_initializer.dart';

/// Starts FitTrack after installing the application's top-level error hooks.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  AppErrorHandler.install();

  final config = SupabaseConfig.fromEnvironment();
  final startup = await const SupabaseInitializer().initialize(config);
  final authRepository = authRepositoryForStartup(startup);
  final profileRepositories = profileRepositoriesForStartup(startup);
  final exerciseRepository = exerciseRepositoryForStartup(startup);
  final workoutRepositories = workoutRepositoriesForStartup(
    startup,
    exerciseRepository: exerciseRepository,
  );
  final cardioActivityRepository = cardioActivityRepositoryForStartup(startup);
  final dailyStepsRepository = dailyStepsRepositoryForStartup(startup);
  final foodRepository = foodRepositoryForStartup(startup);
  final mealRepository = mealRepositoryForStartup(startup);
  final nutritionGoalsRepository = nutritionGoalsRepositoryForStartup(startup);
  final hydrationEntryRepository = hydrationEntryRepositoryForStartup(startup);
  final hydrationGoalRepository = hydrationGoalRepositoryForStartup(startup);
  final weightRepositories = weightRepositoriesForStartup(startup);
  final progressPhotoRepositories = progressPhotoRepositoriesForStartup(
    startup,
  );
  final personalDataRepository = personalDataRepositoryForStartup(startup);
  final homeDashboardRepository = homeDashboardRepositoryForStartup(
    startup,
    workouts: workoutRepositories,
    cardio: cardioActivityRepository,
    meals: mealRepository,
    nutritionGoals: nutritionGoalsRepository,
    hydrationEntries: hydrationEntryRepository,
    hydrationGoals: hydrationGoalRepository,
    steps: dailyStepsRepository,
    weight: weightRepositories,
    fitnessTargets: profileRepositories?.fitnessTargets,
  );
  if (startup case SupabaseInitializationUnavailable(:final error)) {
    _reportUnavailable(error);
  }

  runApp(
    FitTrackApp(
      authRepository: authRepository,
      profileRepositories: profileRepositories,
      exerciseRepository: exerciseRepository,
      workoutRepositories: workoutRepositories,
      cardioActivityRepository: cardioActivityRepository,
      dailyStepsRepository: dailyStepsRepository,
      foodRepository: foodRepository,
      mealRepository: mealRepository,
      nutritionGoalsRepository: nutritionGoalsRepository,
      hydrationEntryRepository: hydrationEntryRepository,
      hydrationGoalRepository: hydrationGoalRepository,
      weightRepositories: weightRepositories,
      progressPhotoRepositories: progressPhotoRepositories,
      personalDataRepository: personalDataRepository,
      homeDashboardRepository: homeDashboardRepository,
      recoveryRedirectUri: config.authRedirectUri,
      signupRedirectUri: config.configuredAuthRedirectUri,
    ),
  );
}

void _reportUnavailable(SupabaseSetupError error) {
  if (kDebugMode) debugPrint('FitTrack startup: $error');
}
