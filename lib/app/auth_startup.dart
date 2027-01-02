import '../features/auth/data/supabase_auth_repository.dart';
import '../features/auth/domain/auth_repository.dart';
import '../features/profile/data/supabase_profile_repositories.dart';
import '../features/profile/domain/profile_data_repositories.dart';
import '../features/workouts/data/custom_exercise_gateway.dart';
import '../features/workouts/data/exercise_repository.dart';
import '../features/workouts/data/local_custom_exercise_cache.dart';
import '../features/workouts/data/local_custom_exercise_media_store.dart';
import '../features/workouts/domain/exercise_repository.dart';
import '../features/workouts/domain/workout_repositories.dart';
import '../features/workouts/data/supabase_workout_template_repository.dart';
import '../features/workouts/data/supabase_workout_session_repositories.dart';
import '../features/workouts/data/workout_session_gateway.dart';
import '../features/workouts/data/workout_template_gateway.dart';
import '../features/cardio/data/cardio_activity_gateway.dart';
import '../features/cardio/data/supabase_cardio_activity_repository.dart';
import '../features/cardio/domain/cardio_activity_repository.dart';
import '../features/steps/data/daily_steps_gateway.dart';
import '../features/steps/data/supabase_daily_steps_repository.dart';
import '../features/steps/domain/daily_steps_repository.dart';
import '../core/services/supabase_initializer.dart';
import '../features/nutrition/data/custom_food_catalog_repository.dart';
import '../features/nutrition/data/custom_food_gateway.dart';
import '../features/nutrition/data/meal_gateway.dart';
import '../features/nutrition/data/supabase_custom_food_repository.dart';
import '../features/nutrition/data/unavailable_food_repository.dart';
import '../features/nutrition/data/supabase_meal_repository.dart';
import '../features/nutrition/data/nutrition_goals_gateway.dart';
import '../features/nutrition/data/supabase_nutrition_goals_repository.dart';
import '../features/nutrition/domain/food_repository.dart';
import '../features/nutrition/domain/meal_repository.dart';
import '../features/nutrition/domain/nutrition_goals_repository.dart';
import '../features/hydration/data/hydration_gateway.dart';
import '../features/hydration/data/supabase_hydration_repositories.dart';
import '../features/hydration/domain/hydration_repository.dart';
import '../features/weight/data/supabase_weight_repositories.dart';
import '../features/weight/data/weight_gateway.dart';
import '../features/weight/domain/weight_repository.dart';
import '../features/progress_photos/data/progress_photo_gateway.dart';
import '../features/progress_photos/data/supabase_progress_photo_repositories.dart';
import '../features/progress_photos/domain/progress_photo_repository.dart';
import '../features/home/domain/home_dashboard_repository.dart';
import '../features/profile/domain/fitness_targets_repository.dart';
import '../features/account_data/domain/account_data_repository.dart';
import '../features/account_data/data/supabase_personal_data_repository.dart';
import '../features/settings/data/supabase_tracking_schedule_repository.dart';
import '../features/settings/data/tracking_schedule_gateway.dart';
import '../features/settings/domain/tracking_schedule_preference.dart';

/// Composes the existing feature repositories for Home's daily data contract.
/// Null repository configuration is retained as an explicit unavailable state.
HomeDashboardRepository? homeDashboardRepositoryForStartup(
  SupabaseInitializationResult startup, {
  required WorkoutRepositories? workouts,
  required CardioActivityRepository? cardio,
  required MealRepository? meals,
  required NutritionGoalsRepository? nutritionGoals,
  required HydrationEntryRepository? hydrationEntries,
  required HydrationGoalRepository? hydrationGoals,
  required DailyStepsRepository? steps,
  required WeightRepositories? weight,
  required FitnessTargetsRepository? fitnessTargets,
}) => switch (startup) {
  SupabaseInitializationSuccess(:final client) => HomeDashboardRepository(
    currentUserId: () => client.auth.currentUser?.id,
    authenticatedUserChanges: client.auth.onAuthStateChange
        .map((event) => event.session?.user.id)
        .distinct(),
    workouts: workouts?.sessions is WorkoutHistoryRepository
        ? workouts!.sessions as WorkoutHistoryRepository
        : null,
    cardio: cardio,
    meals: meals,
    nutritionGoals: nutritionGoals,
    hydrationEntries: hydrationEntries,
    hydrationGoals: hydrationGoals,
    steps: steps,
    weight: weight,
    fitnessTargets: fitnessTargets,
  ),
  SupabaseInitializationUnavailable() => null,
};

/// Selects the app's real repository only after Supabase initialized cleanly.
AuthRepository? authRepositoryForStartup(
  SupabaseInitializationResult startup,
) => switch (startup) {
  SupabaseInitializationSuccess(:final client) => SupabaseAuthRepository(
    client,
  ),
  SupabaseInitializationUnavailable() => null,
};

/// Builds all profile repositories from the already-initialized auth client.
ProfileDataRepositories? profileRepositoriesForStartup(
  SupabaseInitializationResult startup,
) => switch (startup) {
  SupabaseInitializationSuccess(:final client) => ProfileDataRepositories(
    profile: SupabaseProfileRepository(client),
    fitnessProfile: SupabaseFitnessProfileRepository(client),
    fitnessTargets: SupabaseFitnessTargetsRepository(client),
  ),
  SupabaseInitializationUnavailable() => null,
};

/// Always provides the local catalog; Supabase is used only for custom rows,
/// backed by an owner-scoped read-through cache and owner-scoped local media
/// store for offline availability.
ExerciseRepository exerciseRepositoryForStartup(
  SupabaseInitializationResult startup, {
  LocalCustomExerciseCache? customCache,
  LocalCustomExerciseMediaStore? customMediaStore,
}) => switch (startup) {
  SupabaseInitializationSuccess(:final client) => LocalExerciseRepository(
    customGateway: SupabaseCustomExerciseGateway(client),
    customCache: customCache ?? LocalCustomExerciseCache(),
    customMediaStore: customMediaStore ?? LocalCustomExerciseMediaStore(),
  ),
  SupabaseInitializationUnavailable() => const LocalExerciseRepository(),
};

/// Workout template persistence shares the initialized auth client and the
/// same exercise repository that resolves built-in/custom references.
WorkoutRepositories? workoutRepositoriesForStartup(
  SupabaseInitializationResult startup, {
  required ExerciseRepository exerciseRepository,
}) {
  switch (startup) {
    case SupabaseInitializationSuccess(:final client):
      final templates = SupabaseWorkoutTemplateRepository.withGateway(
        SupabaseWorkoutTemplateGateway(client),
        exerciseRepository,
      );
      final sessions = SupabaseWorkoutSessionGateway(client);
      return WorkoutRepositories(
        templates: templates,
        sessions: SupabaseWorkoutSessionRepository(
          sessions,
          exerciseRepository,
          getTemplate: templates.getTemplate,
        ),
        sets: SupabaseWorkoutSetRepository(sessions),
      );
    case SupabaseInitializationUnavailable():
      return null;
  }
}

/// Builds cardio persistence from the same initialized Supabase auth client.
CardioActivityRepository? cardioActivityRepositoryForStartup(
  SupabaseInitializationResult startup, {
  ExerciseRepository? exerciseRepository,
}) => switch (startup) {
  SupabaseInitializationSuccess(:final client) =>
    SupabaseCardioActivityRepository(
      SupabaseCardioActivityGateway(client),
      exercises: exerciseRepository,
    ),
  SupabaseInitializationUnavailable() => null,
};

/// Builds Daily Steps persistence from the same initialized auth client.
DailyStepsRepository? dailyStepsRepositoryForStartup(
  SupabaseInitializationResult startup,
) => switch (startup) {
  SupabaseInitializationSuccess(:final client) => SupabaseDailyStepsRepository(
    SupabaseDailyStepsGateway(client),
  ),
  SupabaseInitializationUnavailable() => null,
};

FoodRepository foodRepositoryForStartup(SupabaseInitializationResult startup) =>
    switch (startup) {
      SupabaseInitializationSuccess(:final client) =>
        CustomFoodCatalogRepository(
          SupabaseCustomFoodRepository(SupabaseCustomFoodGateway(client)),
        ),
      SupabaseInitializationUnavailable() => const UnavailableFoodRepository(),
    };

MealRepository? mealRepositoryForStartup(
  SupabaseInitializationResult startup,
) => switch (startup) {
  SupabaseInitializationSuccess(:final client) => SupabaseMealRepository(
    SupabaseMealGateway(client),
  ),
  SupabaseInitializationUnavailable() => null,
};

NutritionGoalsRepository? nutritionGoalsRepositoryForStartup(
  SupabaseInitializationResult startup,
) => switch (startup) {
  SupabaseInitializationSuccess(:final client) =>
    SupabaseNutritionGoalsRepository(SupabaseNutritionGoalsGateway(client)),
  SupabaseInitializationUnavailable() => null,
};

HydrationEntryRepository? hydrationEntryRepositoryForStartup(
  SupabaseInitializationResult startup,
) => switch (startup) {
  SupabaseInitializationSuccess(:final client) =>
    SupabaseHydrationEntryRepository(SupabaseHydrationGateway(client)),
  SupabaseInitializationUnavailable() => null,
};

HydrationGoalRepository? hydrationGoalRepositoryForStartup(
  SupabaseInitializationResult startup,
) => switch (startup) {
  SupabaseInitializationSuccess(:final client) =>
    SupabaseHydrationGoalRepository(SupabaseHydrationGateway(client)),
  SupabaseInitializationUnavailable() => null,
};

/// Builds weight persistence from the same initialized auth client.
WeightRepositories? weightRepositoriesForStartup(
  SupabaseInitializationResult startup,
) => switch (startup) {
  SupabaseInitializationSuccess(:final client) => WeightRepositories(
    records: SupabaseWeightRecordRepository(SupabaseWeightGateway(client)),
    goals: SupabaseWeightGoalRepository(SupabaseWeightGateway(client)),
    authenticatedUserId: () => client.auth.currentUser?.id,
  ),
  SupabaseInitializationUnavailable() => null,
};

/// Builds private progress-photo metadata and storage access from the existing
/// initialized Supabase client and authenticated session.
ProgressPhotoRepositories? progressPhotoRepositoriesForStartup(
  SupabaseInitializationResult startup,
) => switch (startup) {
  SupabaseInitializationSuccess(:final client) => ProgressPhotoRepositories(
    metadata: SupabaseProgressPhotoRepository(
      SupabaseProgressPhotoMetadataGateway(client),
    ),
    storage: SupabaseProgressPhotoStorageRepository(
      SupabaseProgressPhotoObjectGateway(client),
    ),
    authenticatedUserId: () => client.auth.currentUser?.id,
    authenticatedUserChanges: client.auth.onAuthStateChange
        .map((event) => event.session?.user.id)
        .distinct(),
  ),
  SupabaseInitializationUnavailable() => null,
};

/// Uses the same initialized client so exports retain normal RLS and storage
/// owner policies; account deletion is routed to a trusted Edge Function and
/// purges owner-scoped local custom exercise media on completion.
PersonalDataRepository? personalDataRepositoryForStartup(
  SupabaseInitializationResult startup, {
  LocalCustomExerciseMediaStore? customExerciseMediaStore,
  LocalCustomExerciseCache? customExerciseCache,
}) => switch (startup) {
  SupabaseInitializationSuccess(:final client) =>
    SupabasePersonalDataRepository(
      client,
      customExerciseMediaStore:
          customExerciseMediaStore ?? LocalCustomExerciseMediaStore(),
      customExerciseCache: customExerciseCache ?? LocalCustomExerciseCache(),
    ),
  SupabaseInitializationUnavailable() => null,
};

/// Builds owner-scoped tracking schedule persistence from the same initialized
/// Supabase client.
TrackingSchedulePreferencesRepository? trackingScheduleRepositoryForStartup(
  SupabaseInitializationResult startup,
) => switch (startup) {
  SupabaseInitializationSuccess(:final client) =>
    SupabaseTrackingScheduleRepository(SupabaseTrackingScheduleGateway(client)),
  SupabaseInitializationUnavailable() => null,
};
