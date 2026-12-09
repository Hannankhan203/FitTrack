import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:fittrack/app/auth_startup.dart';
import 'package:fittrack/core/config/supabase_config.dart';
import 'package:fittrack/core/services/supabase_initializer.dart';
import 'package:fittrack/features/auth/data/supabase_auth_repository.dart';
import 'package:fittrack/features/cardio/data/supabase_cardio_activity_repository.dart';
import 'package:fittrack/features/profile/data/supabase_profile_repositories.dart';
import 'package:fittrack/features/workouts/data/supabase_workout_template_repository.dart';
import 'package:fittrack/features/workouts/data/supabase_workout_session_repositories.dart';
import 'package:fittrack/features/steps/data/supabase_daily_steps_repository.dart';
import 'package:fittrack/features/hydration/data/supabase_hydration_repositories.dart';
import 'package:fittrack/features/weight/data/supabase_weight_repositories.dart';
import 'package:fittrack/features/progress_photos/data/supabase_progress_photo_repositories.dart';

void main() {
  const initializer = SupabaseInitializer();
  const validConfig = SupabaseConfig(
    url: 'https://fittrack-example.supabase.co',
    publishableKey: 'sb_publishable_aaaaaaaaaaaaaaaaaaaaaa_bbbbbbbb',
  );

  test(
    'valid initialized configuration selects the Supabase repository',
    () async {
      final client = SupabaseClient(
        validConfig.url,
        validConfig.publishableKey,
      );
      addTearDown(client.dispose);
      final initialized = await initializer.initialize(
        validConfig,
        clientFactory: (_) async => client,
      );

      final repository = authRepositoryForStartup(initialized);
      final profileRepositories = profileRepositoriesForStartup(initialized);
      final exerciseRepository = exerciseRepositoryForStartup(initialized);
      final workoutRepositories = workoutRepositoriesForStartup(
        initialized,
        exerciseRepository: exerciseRepository,
      );
      final cardioRepository = cardioActivityRepositoryForStartup(initialized);
      final stepsRepository = dailyStepsRepositoryForStartup(initialized);
      final hydrationEntries = hydrationEntryRepositoryForStartup(initialized);
      final hydrationGoals = hydrationGoalRepositoryForStartup(initialized);
      final weightRepositories = weightRepositoriesForStartup(initialized);
      final photoRepositories = progressPhotoRepositoriesForStartup(
        initialized,
      );

      expect(repository, isA<SupabaseAuthRepository>());
      expect(profileRepositories?.profile, isA<SupabaseProfileRepository>());
      expect(
        profileRepositories?.fitnessProfile,
        isA<SupabaseFitnessProfileRepository>(),
      );
      expect(
        profileRepositories?.fitnessTargets,
        isA<SupabaseFitnessTargetsRepository>(),
      );
      expect(exerciseRepository.getAllBuiltInExercises(), hasLength(54));
      expect(
        workoutRepositories?.templates,
        isA<SupabaseWorkoutTemplateRepository>(),
      );
      expect(
        workoutRepositories?.sessions,
        isA<SupabaseWorkoutSessionRepository>(),
      );
      expect(workoutRepositories?.sets, isA<SupabaseWorkoutSetRepository>());
      expect(cardioRepository, isA<SupabaseCardioActivityRepository>());
      expect(stepsRepository, isA<SupabaseDailyStepsRepository>());
      expect(hydrationEntries, isA<SupabaseHydrationEntryRepository>());
      expect(hydrationGoals, isA<SupabaseHydrationGoalRepository>());
      expect(
        weightRepositories?.records,
        isA<SupabaseWeightRecordRepository>(),
      );
      expect(weightRepositories?.goals, isA<SupabaseWeightGoalRepository>());
      expect(
        photoRepositories?.metadata,
        isA<SupabaseProgressPhotoRepository>(),
      );
      expect(
        photoRepositories?.storage,
        isA<SupabaseProgressPhotoStorageRepository>(),
      );
      expect(
        exerciseRepository.getBuiltInExerciseById('barbell_curl'),
        isNotNull,
      );
    },
  );

  test('missing configuration keeps authentication unavailable', () async {
    final initialized = await initializer.initialize(
      const SupabaseConfig(url: '', publishableKey: ''),
    );

    expect(authRepositoryForStartup(initialized), isNull);
    expect(profileRepositoriesForStartup(initialized), isNull);
    final exercises = exerciseRepositoryForStartup(initialized);
    expect(
      workoutRepositoriesForStartup(initialized, exerciseRepository: exercises),
      isNull,
    );
    expect(cardioActivityRepositoryForStartup(initialized), isNull);
    expect(dailyStepsRepositoryForStartup(initialized), isNull);
    expect(hydrationEntryRepositoryForStartup(initialized), isNull);
    expect(hydrationGoalRepositoryForStartup(initialized), isNull);
    expect(weightRepositoriesForStartup(initialized), isNull);
    expect(progressPhotoRepositoriesForStartup(initialized), isNull);
    expect(exercises.getAllBuiltInExercises(), hasLength(54));
    expect(exercises.getBuiltInExercisesByCategory('chest'), hasLength(5));
  });
}
