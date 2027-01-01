import 'dart:async';

import 'package:fittrack/app/fit_track_app.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/hydration/data/method_channel_hydration_reminder_service.dart';
import 'package:fittrack/features/hydration/presentation/hydration_page.dart';
import 'package:fittrack/features/nutrition/domain/meal_entry.dart';
import 'package:fittrack/features/nutrition/domain/meal_repository.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_goals.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_goals_repository.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_reminder_settings.dart';
import 'package:fittrack/features/nutrition/presentation/nutrition_page.dart';
import 'package:fittrack/features/nutrition/presentation/nutrition_reminder_controller.dart';
import 'package:fittrack/features/nutrition/presentation/nutrition_reminder_settings_page.dart';
import 'package:fittrack/features/profile/domain/fitness_profile.dart';
import 'package:fittrack/features/profile/domain/personal_profile.dart';
import 'package:fittrack/features/profile/domain/profile_data_result.dart';
import 'package:fittrack/features/profile/domain/profile_values.dart';
import 'package:fittrack/features/progress/domain/tracking_schedule.dart';
import 'package:fittrack/features/settings/domain/tracking_schedule_preference.dart';
import 'package:fittrack/features/steps/data/method_channel_step_notification_service.dart';
import 'package:fittrack/features/steps/presentation/daily_steps_page.dart';
import 'package:fittrack/features/workout_reminders/domain/workout_reminder_settings.dart';
import 'package:fittrack/features/workout_reminders/presentation/workout_reminder_controller.dart';
import 'package:fittrack/features/workout_reminders/presentation/workout_reminder_scope.dart';
import 'package:fittrack/features/workouts/presentation/workouts_page.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_appearance_preference_repository.dart';
import '../fakes/fake_auth_repository.dart';
import '../fakes/fake_profile_repositories.dart';
import '../features/hydration/support/fake_hydration_reminder_repository.dart';
import '../features/hydration/support/fake_hydration_repository.dart';
import '../features/nutrition/support/fake_nutrition_reminder_repository.dart';
import '../features/steps/support/fake_daily_steps_repository.dart';
import '../features/workout_reminders/support/fake_workout_reminder_repository.dart';

const _ownerA = '123e4567-e89b-42d3-a456-426614174021';
const _ownerB = '123e4567-e89b-42d3-a456-426614174022';

class _DelayedRestoreAuthRepository extends FakeAuthRepository {
  _DelayedRestoreAuthRepository({required this.restoreCompleter});

  final Completer<AuthSession> restoreCompleter;

  @override
  Future<AuthSession> restoreSession() async {
    final session = await restoreCompleter.future;
    currentUserId = session.userId;
    return session;
  }
}

class _EmptyMealRepository implements MealRepository {
  @override
  String? get currentUserId => _ownerA;

  @override
  Future<MealRepositoryResult<MealEntry>> add(MealEntryDraft draft) async =>
      const MealRepositoryFailure(MealRepositoryFailureKind.unavailable);

  @override
  Future<MealRepositoryResult<void>> delete(
    String id, {
    DateTime? expectedUpdatedAt,
  }) async =>
      const MealRepositoryFailure(MealRepositoryFailureKind.unavailable);

  @override
  Future<MealRepositoryResult<List<MealEntry>>> listForDate(
    DateTime date, {
    MealType? mealType,
    int limit = 100,
  }) async => const MealRepositorySuccess(<MealEntry>[]);

  @override
  Future<MealRepositoryResult<List<MealEntry>>> listHistory({
    required DateTime from,
    required DateTime through,
    MealType? mealType,
    MealEntry? before,
    int limit = 30,
  }) async => const MealRepositorySuccess(<MealEntry>[]);

  @override
  Future<MealRepositoryResult<MealEntry>> update(
    String id,
    MealEntryDraft draft, {
    DateTime? expectedUpdatedAt,
  }) async =>
      const MealRepositoryFailure(MealRepositoryFailureKind.unavailable);
}

class _EmptyNutritionGoalsRepository implements NutritionGoalsRepository {
  @override
  String? get currentUserId => _ownerA;

  @override
  Future<NutritionGoalsResult<NutritionGoals?>> loadCurrent() async =>
      const NutritionGoalsSuccess<NutritionGoals?>(null);

  @override
  Future<NutritionGoalsResult<NutritionGoals>> save(
    NutritionGoalsDraft draft, {
    DateTime? expectedUpdatedAt,
  }) async =>
      const NutritionGoalsFailure(NutritionGoalsFailureKind.unavailable);
}

class _FakeTrackingScheduleRepository
    implements TrackingSchedulePreferencesRepository {
  final StreamController<String?> _authChanges =
      StreamController<String?>.broadcast();
  String? _userId;
  final List<TrackingScheduleEntry> savedEntries = <TrackingScheduleEntry>[];
  int _idCounter = 1;

  void seedEntry({
    required String userId,
    required TrackingScheduleCategory category,
    required TrackingSchedule schedule,
  }) {
    final now = DateTime.utc(2026, 12, 23, 12);
    final suffix = (_idCounter++).toString().padLeft(12, '0');
    savedEntries.add(
      TrackingScheduleEntry(
        id: '623e4567-e89b-42d3-a456-$suffix',
        userId: userId,
        category: category,
        schedule: schedule,
        createdAt: now,
        updatedAt: now,
      ),
    );
  }

  void setUser(String? userId) {
    _userId = userId;
    _authChanges.add(userId);
  }

  void dispose() {
    _authChanges.close();
  }

  @override
  String? get currentUserId => _userId;

  @override
  Stream<String?> get authenticatedUserChanges => _authChanges.stream;

  @override
  Future<TrackingScheduleResult<TrackingScheduleHistory>> loadHistory() async {
    final owner = _userId;
    if (owner == null) {
      return const TrackingScheduleFailure(
        TrackingScheduleFailureKind.unauthenticated,
      );
    }
    return TrackingScheduleSuccess(
      TrackingScheduleHistory.fromEntries(
        savedEntries.where((entry) => entry.userId == owner),
      ),
    );
  }

  @override
  Future<TrackingScheduleResult<TrackingScheduleEntry>> savePreference({
    required TrackingScheduleCategory category,
    required TrackingSchedule schedule,
    required DateTime effectiveFrom,
  }) async {
    final owner = _userId;
    if (owner == null) {
      return const TrackingScheduleFailure(
        TrackingScheduleFailureKind.unauthenticated,
      );
    }
    final now = DateTime.utc(2026, 12, 30, 10);
    final suffix = (_idCounter++).toString().padLeft(12, '0');
    final entry = TrackingScheduleEntry(
      id: '623e4567-e89b-42d3-a456-$suffix',
      userId: owner,
      category: category,
      schedule: schedule,
      createdAt: now,
      updatedAt: now,
    );
    savedEntries.add(entry);
    return TrackingScheduleSuccess(entry);
  }

  @override
  Future<TrackingScheduleResult<TrackingScheduleEntry>> clearPreference({
    required TrackingScheduleCategory category,
    required DateTime effectiveFrom,
  }) => savePreference(
    category: category,
    schedule: UnconfiguredTrackingSchedule.fromDate(effectiveFrom),
    effectiveFrom: effectiveFrom,
  );
}

FakeProfileRepositories _completeProfilesFor(String owner) {
  return FakeProfileRepositories(
      existingProfile: PersonalProfile(
        userId: owner,
        fullName: 'Alex Morgan',
        preferredMeasurementUnit: MeasurementSystem.metric,
        heightCm: 175,
      ),
      existingFitnessProfile: FitnessProfile(
        userId: owner,
        currentWeightKg: 72,
        preferredWeightUnit: WeightUnit.kg,
        activityLevel: ActivityLevel.moderatelyActive,
        experienceLevel: FitnessExperience.beginner,
        goalCategory: FitnessGoalCategory.maintainWeight,
      ),
    )
    ..profile.ownerUserId = owner
    ..fitness.ownerUserId = owner
    ..targets.ownerUserId = owner;
}

Future<void> _pumpSettledFrames(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump();
}

void main() {
  const stepChannel = MethodChannel(
    MethodChannelStepNotificationService.methodChannelName,
  );

  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(stepChannel, null);
  });

  group('Workout notification tap navigation & app wiring', () {
    testWidgets(
      'cold-start tap is deferred across auth and profile gate, wires WorkoutReminderScope & tracking schedule, handles resume, and opens Workouts tab without prompting permission',
      (tester) async {
        final restoreCompleter = Completer<AuthSession>();
        final auth = _DelayedRestoreAuthRepository(
          restoreCompleter: restoreCompleter,
        );
        final profiles = _completeProfilesFor(_ownerA)
          ..profile.loadOverride = const ProfileDataFailure(
            ProfileFailureKind.unavailable,
          );
        final trackingRepo = _FakeTrackingScheduleRepository()
          ..seedEntry(
            userId: _ownerA,
            category: TrackingScheduleCategory.training,
            schedule: FixedWeekdaysTrackingSchedule(
              weekdays: const <int>{1, 3, 5},
              effectiveFrom: DateTime.utc(2026, 12, 21),
            ),
          );
        final now = DateTime(2026, 12, 30, 10, 0);
        final workoutRepo = FakeWorkoutReminderRepository(now: () => now)
          ..pendingDestination = const WorkoutNotificationDestination(
            destination: WorkoutNotificationDestination.destinationWorkouts,
          );
        final workoutController = WorkoutReminderController(
          repository: workoutRepo,
          now: () => now,
        );

        addTearDown(() async {
          workoutController.dispose();
          trackingRepo.dispose();
          await auth.changes.close();
        });

        await tester.pumpWidget(
          FitTrackMotionScope(
            config: const FitTrackMotionConfig(reducedMotion: true),
            child: FitTrackApp(
              authRepository: auth,
              profileRepositories: profiles.bundle,
              trackingScheduleRepository: trackingRepo,
              workoutReminderRepository: workoutRepo,
              workoutReminderController: workoutController,
              appearancePreferenceRepository:
                  FakeAppearancePreferenceRepository(),
            ),
          ),
        );
        await tester.pump();

        expect(
          workoutController.pendingDestination?.destination,
          WorkoutNotificationDestination.destinationWorkouts,
        );
        expect(workoutRepo.requestPermissionCalls, 0);

        trackingRepo.setUser(_ownerA);
        restoreCompleter.complete(
          const AuthSession(AuthSessionStatus.authenticated, userId: _ownerA),
        );
        await _pumpSettledFrames(tester);

        expect(find.byKey(const Key('profile_gate_retry')), findsOneWidget);
        expect(
          workoutController.pendingDestination?.destination,
          WorkoutNotificationDestination.destinationWorkouts,
        );

        profiles.profile.loadOverride = null;
        await tester.tap(find.byKey(const Key('profile_gate_retry')));
        await _pumpSettledFrames(tester);

        expect(
          tester
              .widget<NavigationBar>(find.byType(NavigationBar))
              .selectedIndex,
          1,
        );
        final workoutsPage = tester.widget<WorkoutsPage>(
          find.byType(WorkoutsPage),
        );
        expect(workoutsPage.visible, isTrue);
        expect(workoutController.pendingDestination, isNull);
        expect(workoutRepo.requestPermissionCalls, 0);

        // WorkoutReminderScope is mounted above AppShell routes.
        final shellContext = tester.element(find.byType(NavigationBar));
        expect(
          WorkoutReminderScope.maybeOf(shellContext),
          same(workoutController),
        );

        // TrackingPreferencesController weekday schedule was synced.
        expect(
          workoutRepo.syncedWeekdaySchedulesLog.any(
            (entry) =>
                entry.ownerUserId == _ownerA &&
                entry.weekdays != null &&
                entry.weekdays!.containsAll(const <int>[1, 3, 5]),
          ),
          isTrue,
        );

        // AppLifecycleState.resumed triggers handleAppResumed() without prompting permission.
        final settingsReadsBeforeResume = workoutRepo.getSettingsCalls;
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await _pumpSettledFrames(tester);
        expect(
          workoutRepo.getSettingsCalls,
          greaterThan(settingsReadsBeforeResume),
        );
        expect(workoutRepo.requestPermissionCalls, 0);
      },
    );

    testWidgets(
      'warm-start tap pops pushed settings route, switches to Workouts tab, avoids duplicate refreshes, and preserves Steps, Hydration, and Nutrition routing',
      (tester) async {
        final previousPlatform = debugDefaultTargetPlatformOverride;
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        try {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(stepChannel, (call) async => null);

          final auth = FakeAuthRepository(
            initialStatus: AuthSessionStatus.authenticated,
            initialUserId: _ownerA,
          );
          final profiles = _completeProfilesFor(_ownerA);
          final hydration = FakeHydrationRepository();
          final stepsRepo = FakeDailyStepsRepository();
          final hydrationReminderRepo = FakeHydrationReminderRepository();
          final nutritionRepo = FakeNutritionReminderRepository();
          final nutritionController = NutritionReminderController(
            repository: nutritionRepo,
          );
          final workoutRepo = FakeWorkoutReminderRepository();
          final workoutController = WorkoutReminderController(
            repository: workoutRepo,
          );

          addTearDown(() async {
            workoutController.dispose();
            nutritionController.dispose();
            await auth.changes.close();
          });

          await tester.pumpWidget(
            FitTrackMotionScope(
              config: const FitTrackMotionConfig(reducedMotion: true),
              child: FitTrackApp(
                authRepository: auth,
                profileRepositories: profiles.bundle,
                dailyStepsRepository: stepsRepo,
                hydrationEntryRepository: hydration.entryRepository,
                hydrationGoalRepository: hydration.goalRepository,
                hydrationReminderRepository: hydrationReminderRepo,
                mealRepository: _EmptyMealRepository(),
                nutritionGoalsRepository: _EmptyNutritionGoalsRepository(),
                nutritionReminderRepository: nutritionRepo,
                nutritionReminderController: nutritionController,
                workoutReminderRepository: workoutRepo,
                workoutReminderController: workoutController,
                appearancePreferenceRepository:
                    FakeAppearancePreferenceRepository(),
              ),
            ),
          );
          await _pumpSettledFrames(tester);

          // Push a child route, then deliver warm-start 'workouts' tap.
          Navigator.of(tester.element(find.byType(NavigationBar))).push<void>(
            MaterialPageRoute<void>(
              builder: (_) => const NutritionReminderSettingsPage(),
            ),
          );
          await _pumpSettledFrames(tester);
          expect(find.byType(NutritionReminderSettingsPage), findsOneWidget);

          workoutRepo.emitWarmDestination(
            const WorkoutNotificationDestination(
              destination: WorkoutNotificationDestination.destinationWorkouts,
            ),
          );
          await _pumpSettledFrames(tester);
          await tester.pump(const Duration(milliseconds: 500));
          await tester.pump();

          expect(find.byType(NutritionReminderSettingsPage), findsNothing);
          expect(
            tester
                .widget<NavigationBar>(find.byType(NavigationBar))
                .selectedIndex,
            1,
          );
          final workoutsPage = tester.widget<WorkoutsPage>(
            find.byType(WorkoutsPage),
          );
          expect(workoutsPage.visible, isTrue);
          expect(workoutController.pendingDestination, isNull);
          final firstRefreshVersion = workoutsPage.refreshVersion;

          // Additional frames do not double-consume or re-increment refreshVersion.
          await _pumpSettledFrames(tester);
          expect(
            tester
                .widget<WorkoutsPage>(find.byType(WorkoutsPage))
                .refreshVersion,
            firstRefreshVersion,
          );

          // Steps notification routing still opens DailyStepsPage cleanly.
          await TestDefaultBinaryMessengerBinding
              .instance
              .defaultBinaryMessenger
              .handlePlatformMessage(
                MethodChannelStepNotificationService.methodChannelName,
                const StandardMethodCodec().encodeMethodCall(
                  const MethodCall(
                    MethodChannelStepNotificationService
                        .methodOnOpenDestination,
                    MethodChannelStepNotificationService.destinationDailySteps,
                  ),
                ),
                (_) {},
              );
          await _pumpSettledFrames(tester);
          expect(find.byType(DailyStepsPage), findsOneWidget);

          // Nutrition notification routing still pops child route and opens Meals.
          nutritionRepo.destinationHandler?.call(
            const NutritionNotificationDestination(
              destination:
                  NutritionNotificationDestination.destinationNutrition,
              mealType: MealType.breakfast,
            ),
          );
          await _pumpSettledFrames(tester);
          await tester.pump(const Duration(milliseconds: 500));
          await tester.pump();
          expect(find.byType(DailyStepsPage), findsNothing);
          final nutritionPage = tester.widget<NutritionPage>(
            find.byType(NutritionPage),
          );
          expect(nutritionPage.requestedSection, 2);
          expect(nutritionPage.requestedMealType, MealType.breakfast);

          // Hydration notification routing still opens HydrationPage cleanly.
          hydrationReminderRepo.destinationHandler?.call(
            MethodChannelHydrationReminderService.destinationHydration,
          );
          await _pumpSettledFrames(tester);
          expect(find.byType(HydrationPage), findsOneWidget);
        } finally {
          debugDefaultTargetPlatformOverride = previousPlatform;
        }
      },
    );

    testWidgets(
      'sign-out invalidates stale pending workout destination before another account signs in',
      (tester) async {
        final auth = FakeAuthRepository(
          initialStatus: AuthSessionStatus.authenticated,
          initialUserId: _ownerA,
        );
        final profiles = _completeProfilesFor(_ownerA);
        final workoutRepo = FakeWorkoutReminderRepository();
        final workoutController = WorkoutReminderController(
          repository: workoutRepo,
        );

        addTearDown(() async {
          workoutController.dispose();
          await auth.changes.close();
        });

        await tester.pumpWidget(
          FitTrackMotionScope(
            config: const FitTrackMotionConfig(reducedMotion: true),
            child: FitTrackApp(
              authRepository: auth,
              profileRepositories: profiles.bundle,
              workoutReminderRepository: workoutRepo,
              workoutReminderController: workoutController,
              appearancePreferenceRepository:
                  FakeAppearancePreferenceRepository(),
            ),
          ),
        );
        await _pumpSettledFrames(tester);

        await auth.signOut();
        await _pumpSettledFrames(tester);

        workoutRepo.emitWarmDestination(
          const WorkoutNotificationDestination(
            destination: WorkoutNotificationDestination.destinationWorkouts,
          ),
        );
        await _pumpSettledFrames(tester);
        expect(workoutController.pendingDestination, isNull);

        profiles
          ..profile.ownerUserId = _ownerB
          ..fitness.ownerUserId = _ownerB
          ..targets.ownerUserId = _ownerB
          ..profile.existingProfile = PersonalProfile(
            userId: _ownerB,
            fullName: 'Jordan Lee',
            preferredMeasurementUnit: MeasurementSystem.metric,
            heightCm: 170,
          )
          ..fitness.existingProfile = FitnessProfile(
            userId: _ownerB,
            currentWeightKg: 68,
            preferredWeightUnit: WeightUnit.kg,
            activityLevel: ActivityLevel.lightlyActive,
            experienceLevel: FitnessExperience.intermediate,
            goalCategory: FitnessGoalCategory.maintainWeight,
          );
        auth.emitSession(AuthSessionStatus.authenticated, userId: _ownerB);
        await _pumpSettledFrames(tester);

        expect(workoutController.pendingDestination, isNull);
        expect(
          tester
              .widget<NavigationBar>(find.byType(NavigationBar))
              .selectedIndex,
          0,
        );
      },
    );
  });
}
