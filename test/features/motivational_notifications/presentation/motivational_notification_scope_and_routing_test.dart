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
import 'package:fittrack/features/hydration/presentation/hydration_repository_scope.dart';
import 'package:fittrack/features/motivational_notifications/domain/motivational_notification_settings.dart';
import 'package:fittrack/features/motivational_notifications/presentation/motivational_notification_controller.dart';
import 'package:fittrack/features/motivational_notifications/presentation/motivational_notification_scope.dart';
import 'package:fittrack/features/motivational_notifications/presentation/motivational_notification_settings_page.dart';
import 'package:fittrack/features/nutrition/data/method_channel_nutrition_reminder_service.dart';
import 'package:fittrack/features/nutrition/data/unavailable_food_repository.dart';
import 'package:fittrack/features/nutrition/presentation/food_repository_scope.dart';
import 'package:fittrack/features/profile/domain/fitness_profile.dart';
import 'package:fittrack/features/profile/domain/personal_profile.dart';
import 'package:fittrack/features/profile/domain/profile_values.dart';
import 'package:fittrack/features/profile/presentation/profile_repository_scope.dart';
import 'package:fittrack/features/steps/data/method_channel_step_notification_service.dart';
import 'package:fittrack/features/steps/presentation/daily_steps_repository_scope.dart';
import 'package:fittrack/features/workout_reminders/data/method_channel_workout_reminder_service.dart';
import 'package:fittrack/features/workouts/data/exercise_repository.dart';
import 'package:fittrack/features/workouts/presentation/exercise_repository_scope.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../fakes/fake_auth_repository.dart';
import '../../../fakes/fake_profile_repositories.dart';
import '../../hydration/support/fake_hydration_repository.dart';
import '../../steps/support/fake_daily_steps_repository.dart';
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
                          data: MediaQuery.of(context).copyWith(
                            disableAnimations: true,
                          ),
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

  group('MotivationalNotificationScope & AppShell routing', () {
    testWidgets('exposes controller, settings, permission, and state', (
      tester,
    ) async {
      final repo = FakeMotivationalNotificationRepository();
      final controller = MotivationalNotificationController(repository: repo);
      addTearDown(controller.dispose);
      await controller.syncOwner(_ownerA);

      MotivationalNotificationController? seenController;
      MotivationalNotificationSettings? seenSettings;
      MotivationalNotificationPermissionSnapshot? seenPermission;
      MotivationalNotificationState? seenState;

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: MotivationalNotificationScope(
            controller: controller,
            child: Builder(
              builder: (context) {
                seenController = MotivationalNotificationScope.of(context);
                seenSettings = MotivationalNotificationScope.settingsOf(
                  context,
                );
                seenPermission = MotivationalNotificationScope.permissionOf(
                  context,
                );
                seenState = MotivationalNotificationScope.stateOf(context);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      expect(seenController, same(controller));
      expect(seenSettings, equals(controller.settings));
      expect(seenPermission, equals(controller.permission));
      expect(seenState, equals(controller.notificationState));
    });

    testWidgets(
      'AppShell defers motivation destination while auth initializes and opens MotivationalNotificationSettingsPage when authenticated',
      (tester) async {
        final restoreCompleter = Completer<AuthSession>();
        final authRepo = _DelayedRestoreAuthRepository(restoreCompleter);
        final authController = AuthSessionController(authRepo);
        final repo = FakeMotivationalNotificationRepository()
          ..pendingDestination = const MotivationalNotificationDestination(
            destination: MotivationalNotificationDestination.destinationMotivation,
          );
        final motivationalController = MotivationalNotificationController(
          repository: repo,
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

        // Destination must remain pending while auth is initializing.
        expect(motivationalController.pendingDestination?.isMotivation, isTrue);
        expect(
          find.byType(MotivationalNotificationSettingsPage),
          findsNothing,
        );

        // Complete auth restore as owner A -> controller activates while
        // preserving the cold-start destination, and AppShell pushes the
        // dedicated MotivationalNotificationSettingsPage.
        final startFuture = authController.start();
        restoreCompleter.complete(
          const AuthSession(AuthSessionStatus.authenticated, userId: _ownerA),
        );
        await startFuture;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump();

        expect(motivationalController.pendingDestination, isNull);
        expect(
          find.byType(MotivationalNotificationSettingsPage),
          findsOneWidget,
        );
      },
    );
  });
}
