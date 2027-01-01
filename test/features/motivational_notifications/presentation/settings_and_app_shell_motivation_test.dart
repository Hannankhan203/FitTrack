import 'dart:async';

import 'package:fittrack/app/presentation/app_shell.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/auth/presentation/auth_repository_scope.dart';
import 'package:fittrack/features/home/domain/home_dashboard_repository.dart';
import 'package:fittrack/features/home/presentation/home_dashboard_repository_scope.dart';
import 'package:fittrack/features/hydration/data/method_channel_hydration_reminder_service.dart';
import 'package:fittrack/features/hydration/presentation/hydration_reminder_controller.dart';
import 'package:fittrack/features/hydration/presentation/hydration_reminder_scope.dart';
import 'package:fittrack/features/hydration/presentation/hydration_repository_scope.dart';
import 'package:fittrack/features/motivational_notifications/domain/motivational_notification_settings.dart';
import 'package:fittrack/features/motivational_notifications/presentation/motivational_notification_controller.dart';
import 'package:fittrack/features/motivational_notifications/presentation/motivational_notification_scope.dart';
import 'package:fittrack/features/motivational_notifications/presentation/motivational_notification_settings_page.dart';
import 'package:fittrack/features/nutrition/data/method_channel_nutrition_reminder_service.dart';
import 'package:fittrack/features/nutrition/data/unavailable_food_repository.dart';
import 'package:fittrack/features/nutrition/presentation/food_repository_scope.dart';
import 'package:fittrack/features/nutrition/presentation/nutrition_reminder_controller.dart';
import 'package:fittrack/features/nutrition/presentation/nutrition_reminder_scope.dart';
import 'package:fittrack/features/profile/domain/fitness_profile.dart';
import 'package:fittrack/features/profile/domain/personal_profile.dart';
import 'package:fittrack/features/profile/domain/profile_values.dart';
import 'package:fittrack/features/profile/presentation/profile_repository_scope.dart';
import 'package:fittrack/features/settings/presentation/settings_page.dart';
import 'package:fittrack/features/steps/data/method_channel_step_notification_service.dart';
import 'package:fittrack/features/steps/presentation/daily_steps_repository_scope.dart';
import 'package:fittrack/features/workouts/data/exercise_repository.dart';
import 'package:fittrack/features/workouts/presentation/exercise_repository_scope.dart';
import 'package:fittrack/features/workout_reminders/data/method_channel_workout_reminder_service.dart';
import 'package:fittrack/features/workout_reminders/presentation/workout_reminder_controller.dart';
import 'package:fittrack/features/workout_reminders/presentation/workout_reminder_scope.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../fakes/fake_auth_repository.dart';
import '../../../fakes/fake_profile_repositories.dart';
import '../../hydration/support/fake_hydration_reminder_repository.dart';
import '../../hydration/support/fake_hydration_repository.dart';
import '../../nutrition/support/fake_nutrition_reminder_repository.dart';
import '../../steps/support/fake_daily_steps_repository.dart';
import '../../workout_reminders/support/fake_workout_reminder_repository.dart';
import '../support/fake_motivational_notification_repository.dart';

const _ownerA = '123e4567-e89b-42d3-a456-426614174001';

class _DelayedRestoreAuthRepository extends FakeAuthRepository {
  _DelayedRestoreAuthRepository(this.restoreCompleter);

  final Completer<AuthSession> restoreCompleter;

  @override
  Future<AuthSession> restoreSession() async {
    final session = await restoreCompleter.future;
    currentUserId = session.userId;
    return session;
  }
}

Future<void> _pumpSettledFrames(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 650));
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump();
}

Future<void> _pumpAppShellWithScopes(
  WidgetTester tester, {
  required FakeAuthRepository authRepo,
  required AuthSessionController authController,
  required MotivationalNotificationController motivationalController,
}) async {
  final stepsRepository = FakeDailyStepsRepository();
  final dashboardRepo = HomeDashboardRepository(
    currentUserId: () => authRepo.currentUserId,
    steps: stepsRepository,
  );
  final hydration = FakeHydrationRepository();
  final profiles =
      FakeProfileRepositories(
          existingProfile: PersonalProfile(
            userId: _ownerA,
            fullName: 'Alex Morgan',
            preferredMeasurementUnit: MeasurementSystem.metric,
            heightCm: 175,
          ),
          existingFitnessProfile: FitnessProfile(
            userId: _ownerA,
            currentWeightKg: 72,
            preferredWeightUnit: WeightUnit.kg,
            activityLevel: ActivityLevel.moderatelyActive,
            experienceLevel: FitnessExperience.beginner,
            goalCategory: FitnessGoalCategory.maintainWeight,
          ),
        )
        ..profile.ownerUserId = _ownerA
        ..fitness.ownerUserId = _ownerA
        ..targets.ownerUserId = _ownerA;

  addTearDown(dashboardRepo.dispose);

  await tester.pumpWidget(
    FitTrackMotionScope(
      config: const FitTrackMotionConfig(reducedMotion: true),
      child: DailyStepsRepositoryScope(
        repository: stepsRepository,
        child: HomeDashboardRepositoryScope(
          repository: dashboardRepo,
          child: HydrationRepositoryScope(
            entries: hydration.entryRepository,
            goals: hydration.goalRepository,
            child: FoodRepositoryScope(
              repository: const UnavailableFoodRepository(),
              child: ExerciseRepositoryScope(
                repository: const LocalExerciseRepository(),
                child: ProfileRepositoryScope(
                  repositories: profiles.bundle,
                  child: AuthRepositoryScope(
                    repository: authRepo,
                    sessionController: authController,
                    child: MotivationalNotificationScope(
                      controller: motivationalController,
                      child: MaterialApp(
                        theme: AppTheme.light,
                        builder: (context, child) => MediaQuery(
                          data: MediaQuery.of(context)
                              .copyWith(disableAnimations: true),
                          child: child!,
                        ),
                        home: const AppShell(),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channels = <MethodChannel>[
    MethodChannel(MethodChannelStepNotificationService.methodChannelName),
    MethodChannel(MethodChannelHydrationReminderService.methodChannelName),
    MethodChannel(MethodChannelNutritionReminderService.methodChannelName),
    MethodChannel(MethodChannelWorkoutReminderService.methodChannelName),
  ];

  tearDown(() {
    for (final channel in channels) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    }
  });

  group('SettingsPage motivational tile integration', () {
    testWidgets(
      'hides Motivational Notifications tile when scope is absent',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: SettingsPage(onEditProfile: () {}),
          ),
        );
        await tester.pump();

        expect(
          find.byKey(const Key('settings_motivational_notifications')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'shows separate Motivational Notifications tile alongside existing notification tiles and navigates to settings page',
      (tester) async {
        final hydrationController = HydrationReminderController(
          reminderRepository: FakeHydrationReminderRepository(),
        );
        final nutritionController = NutritionReminderController(
          repository: FakeNutritionReminderRepository(),
        );
        final workoutController = WorkoutReminderController(
          repository: FakeWorkoutReminderRepository(),
        );
        final motivationalRepo = FakeMotivationalNotificationRepository();
        final motivationalController = MotivationalNotificationController(
          repository: motivationalRepo,
        );
        addTearDown(() {
          hydrationController.dispose();
          nutritionController.dispose();
          workoutController.dispose();
          motivationalController.dispose();
        });
        await motivationalController.syncOwner(_ownerA);

        await tester.pumpWidget(
          HydrationReminderScope(
            controller: hydrationController,
            child: NutritionReminderScope(
              controller: nutritionController,
              child: WorkoutReminderScope(
                controller: workoutController,
                child: MotivationalNotificationScope(
                  controller: motivationalController,
                  child: MaterialApp(
                    theme: AppTheme.light,
                    home: SettingsPage(onEditProfile: () {}),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        // Existing notification tiles remain unchanged.
        expect(
          find.byKey(const Key('settings_hydration_reminders')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('settings_meal_reminders')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('settings_workout_reminders')),
          findsOneWidget,
        );

        final tile = find.byKey(
          const Key('settings_motivational_notifications'),
        );
        expect(tile, findsOneWidget);
        await tester.ensureVisible(tile);
        await tester.tap(tile);
        await _pumpSettledFrames(tester);

        expect(motivationalController.isSettingsPageOpen, isTrue);
        expect(
          find.byType(MotivationalNotificationSettingsPage),
          findsOneWidget,
        );

        await tester.pageBack();
        await _pumpSettledFrames(tester);
        expect(motivationalController.isSettingsPageOpen, isFalse);
        expect(
          find.byType(MotivationalNotificationSettingsPage),
          findsNothing,
        );
      },
    );
  });

  group('AppShell motivational notification destination routing', () {
    testWidgets(
      'handles cold-start deferred tap and deduplicates foreground taps to MotivationalNotificationSettingsPage',
      (tester) async {
        final restoreCompleter = Completer<AuthSession>();
        final authRepo = _DelayedRestoreAuthRepository(restoreCompleter);
        final authController = AuthSessionController(authRepo);
        final motivationalRepo = FakeMotivationalNotificationRepository()
          ..pendingDestination = const MotivationalNotificationDestination(
            destination: MotivationalNotificationDestination.destinationMotivation,
          );
        final motivationalController = MotivationalNotificationController(
          repository: motivationalRepo,
        );
        addTearDown(() {
          motivationalController.dispose();
          authController.dispose();
          authRepo.changes.close();
        });

        motivationalController.bindAuthController(authController);
        await _pumpAppShellWithScopes(
          tester,
          authRepo: authRepo,
          authController: authController,
          motivationalController: motivationalController,
        );
        await tester.pump();

        // Deferred while auth is initializing.
        expect(
          find.byType(MotivationalNotificationSettingsPage),
          findsNothing,
        );
        expect(motivationalController.pendingDestination?.isMotivation, isTrue);

        // Auth completes -> routes directly to MotivationalNotificationSettingsPage.
        final startFuture = authController.start();
        restoreCompleter.complete(
          const AuthSession(AuthSessionStatus.authenticated, userId: _ownerA),
        );
        await startFuture;
        await _pumpSettledFrames(tester);

        expect(motivationalController.pendingDestination, isNull);
        expect(
          find.byType(MotivationalNotificationSettingsPage),
          findsOneWidget,
        );

        // Foreground duplicate tap while already open must not push a second route.
        motivationalRepo.emitDestination(
          const MotivationalNotificationDestination(
            destination: MotivationalNotificationDestination.destinationMotivation,
          ),
        );
        await _pumpSettledFrames(tester);
        expect(
          find.byType(
            MotivationalNotificationSettingsPage,
            skipOffstage: false,
          ),
          findsOneWidget,
        );

        // Closing returns to AppShell cleanly.
        await tester.pageBack();
        await _pumpSettledFrames(tester);
        expect(motivationalController.isSettingsPageOpen, isFalse);
        expect(
          find.byType(MotivationalNotificationSettingsPage),
          findsNothing,
        );

        // Subsequent foreground tap opens settings page again.
        motivationalRepo.emitDestination(
          const MotivationalNotificationDestination(
            destination: MotivationalNotificationDestination.destinationMotivation,
          ),
        );
        await _pumpSettledFrames(tester);
        expect(motivationalController.isSettingsPageOpen, isTrue);
        expect(
          find.byType(MotivationalNotificationSettingsPage),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'does not push a duplicate MotivationalNotificationSettingsPage when already opened outside notification routing',
      (tester) async {
        final authRepo = FakeAuthRepository(
          initialStatus: AuthSessionStatus.authenticated,
          initialUserId: _ownerA,
        );
        final authController = AuthSessionController(authRepo);
        final motivationalRepo = FakeMotivationalNotificationRepository();
        final motivationalController = MotivationalNotificationController(
          repository: motivationalRepo,
        );
        addTearDown(() {
          motivationalController.dispose();
          authController.dispose();
          authRepo.changes.close();
        });

        await authController.start();
        motivationalController.bindAuthController(authController);
        await _pumpAppShellWithScopes(
          tester,
          authRepo: authRepo,
          authController: authController,
          motivationalController: motivationalController,
        );
        await _pumpSettledFrames(tester);

        // Simulate opening MotivationalNotificationSettingsPage manually (as Settings does).
        Navigator.of(tester.element(find.byType(AppShell))).push<void>(
          MaterialPageRoute<void>(
            builder: (_) => const MotivationalNotificationSettingsPage(),
          ),
        );
        await _pumpSettledFrames(tester);
        expect(motivationalController.isSettingsPageOpen, isTrue);
        expect(
          find.byType(MotivationalNotificationSettingsPage),
          findsOneWidget,
        );

        // Warm-start tap while already open must be cleared without pushing a second route.
        motivationalRepo.emitDestination(
          const MotivationalNotificationDestination(
            destination: MotivationalNotificationDestination.destinationMotivation,
          ),
        );
        await _pumpSettledFrames(tester);
        expect(motivationalController.pendingDestination, isNull);
        expect(
          find.byType(
            MotivationalNotificationSettingsPage,
            skipOffstage: false,
          ),
          findsOneWidget,
        );

        // After closing the page, a subsequent tap opens it normally.
        await tester.pageBack();
        await _pumpSettledFrames(tester);
        expect(motivationalController.isSettingsPageOpen, isFalse);
        expect(
          find.byType(MotivationalNotificationSettingsPage),
          findsNothing,
        );

        motivationalRepo.emitDestination(
          const MotivationalNotificationDestination(
            destination: MotivationalNotificationDestination.destinationMotivation,
          ),
        );
        await _pumpSettledFrames(tester);
        expect(motivationalController.isSettingsPageOpen, isTrue);
        expect(
          find.byType(MotivationalNotificationSettingsPage),
          findsOneWidget,
        );
      },
    );
  });
}
