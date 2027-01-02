import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'app/auth_startup.dart';
import 'app/fit_track_app.dart';
import 'core/config/supabase_config.dart';
import 'core/config/supabase_environment_loader.dart';
import 'core/errors/app_error_handler.dart';
import 'core/errors/supabase_setup_error.dart';
import 'core/services/auth_callback_url_cleaner.dart';
import 'core/services/supabase_initializer.dart';
import 'features/workouts/data/local_custom_exercise_cache.dart';
import 'features/workouts/data/local_custom_exercise_media_store.dart';

/// Starts FitTrack after installing the application's top-level error hooks.
Future<void> main() => startFitTrack();

/// Injectable startup seam for deterministic configuration/startup tests.
Future<void> startFitTrack({
  SupabaseEnvironmentLoader? environmentLoader,
}) async {
  WidgetsFlutterBinding.ensureInitialized();
  AppErrorHandler.install();

  final initialized = await loadSupabaseForStartup(
    environmentLoader: environmentLoader,
  );
  final config = initialized.config;
  final startup = initialized.startup;
  final authRepository = authRepositoryForStartup(startup);
  final profileRepositories = profileRepositoriesForStartup(startup);
  final customExerciseCache = LocalCustomExerciseCache();
  final customExerciseMediaStore = LocalCustomExerciseMediaStore();
  final exerciseRepository = exerciseRepositoryForStartup(
    startup,
    customCache: customExerciseCache,
    customMediaStore: customExerciseMediaStore,
  );
  final workoutRepositories = workoutRepositoriesForStartup(
    startup,
    exerciseRepository: exerciseRepository,
  );
  final cardioActivityRepository = cardioActivityRepositoryForStartup(
    startup,
    exerciseRepository: exerciseRepository,
  );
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
  final personalDataRepository = personalDataRepositoryForStartup(
    startup,
    customExerciseMediaStore: customExerciseMediaStore,
    customExerciseCache: customExerciseCache,
  );
  final trackingScheduleRepository = trackingScheduleRepositoryForStartup(
    startup,
  );
  final authUnavailableMessage = switch (startup) {
    SupabaseInitializationUnavailable(:final error) => error.message,
    SupabaseInitializationSuccess() => null,
  };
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

  final callbackUrlCleaner = AuthCallbackUrlCleaner();
  final (
    initialCallbackNotice,
    initialCallbackFlow,
    initialCallbackUri,
  ) = switch (startup) {
    SupabaseInitializationSuccess(
      :final initialCallbackNotice,
      :final initialCallbackFlow,
      :final initialCallbackUri,
    ) =>
      (initialCallbackNotice, initialCallbackFlow, initialCallbackUri),
    SupabaseInitializationUnavailable() => (null, null, null),
  };

  runApp(
    FitTrackApp(
      authRepository: authRepository,
      profileRepositories: profileRepositories,
      exerciseRepository: exerciseRepository,
      exerciseMediaStore: customExerciseMediaStore,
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
      trackingScheduleRepository: trackingScheduleRepository,
      homeDashboardRepository: homeDashboardRepository,
      recoveryRedirectUri: config.resolvedRecoveryRedirectUri,
      signupRedirectUri: config.resolvedSignupRedirectUri,
      authUnavailableMessage: authUnavailableMessage,
      initialCallbackNotice: initialCallbackNotice,
      initialCallbackFlow: initialCallbackFlow,
      initialCallbackUri: initialCallbackUri,
      onCleanCallbackUri: callbackUrlCleaner.cleanIfNeeded,
    ),
  );
}

/// Orders local JSON asset loading before SDK initialization for the application
/// and for deterministic, injected startup tests.
Future<({SupabaseConfig config, SupabaseInitializationResult startup})>
loadSupabaseForStartup({
  SupabaseEnvironmentLoader? environmentLoader,
  SupabaseInitializer initializer = const SupabaseInitializer(),
  SupabaseClientFactory? clientFactory,
}) async {
  final config = await (environmentLoader ?? SupabaseEnvironmentLoader())
      .load();
  final startup = await initializer.initialize(
    config,
    clientFactory: clientFactory,
  );
  return (config: config, startup: startup);
}

void _reportUnavailable(SupabaseSetupError error) {
  if (kDebugMode) debugPrint('FitTrack startup: $error');
}
