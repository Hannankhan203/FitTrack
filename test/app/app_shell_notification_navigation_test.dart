import 'package:fittrack/app/presentation/app_shell.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/auth/presentation/auth_repository_scope.dart';
import 'package:fittrack/features/home/domain/home_dashboard_repository.dart';
import 'package:fittrack/features/home/presentation/home_dashboard_repository_scope.dart';
import 'package:fittrack/features/hydration/presentation/hydration_repository_scope.dart';
import 'package:fittrack/features/nutrition/data/unavailable_food_repository.dart';
import 'package:fittrack/features/nutrition/presentation/food_repository_scope.dart';
import 'package:fittrack/features/profile/domain/fitness_profile.dart';
import 'package:fittrack/features/profile/domain/personal_profile.dart';
import 'package:fittrack/features/profile/domain/profile_values.dart';
import 'package:fittrack/features/profile/presentation/profile_repository_scope.dart';
import 'package:fittrack/features/steps/data/method_channel_step_notification_service.dart';
import 'package:fittrack/features/steps/presentation/daily_steps_page.dart';
import 'package:fittrack/features/steps/presentation/daily_steps_repository_scope.dart';
import 'package:fittrack/features/workouts/data/exercise_repository.dart';
import 'package:fittrack/features/workouts/presentation/exercise_repository_scope.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fakes/fake_auth_repository.dart';
import '../fakes/fake_profile_repositories.dart';
import '../features/hydration/support/fake_hydration_repository.dart';
import '../features/steps/support/fake_daily_steps_repository.dart';

Future<void> _pumpAppShell(
  WidgetTester tester, {
  required FakeDailyStepsRepository stepsRepository,
}) async {
  final dashboardRepo = HomeDashboardRepository(
    currentUserId: () => fakeStepsOwner,
    steps: stepsRepository,
  );
  final auth = FakeAuthRepository(
    initialStatus: AuthSessionStatus.authenticated,
    initialUserId: fakeStepsOwner,
  );
  final session = AuthSessionController(auth);
  await session.start();
  final hydration = FakeHydrationRepository();
  final profiles =
      FakeProfileRepositories(
          existingProfile: PersonalProfile(
            userId: fakeStepsOwner,
            fullName: 'Alex Morgan',
            preferredMeasurementUnit: MeasurementSystem.metric,
            heightCm: 175,
          ),
          existingFitnessProfile: FitnessProfile(
            userId: fakeStepsOwner,
            currentWeightKg: 72,
            preferredWeightUnit: WeightUnit.kg,
            activityLevel: ActivityLevel.moderatelyActive,
            experienceLevel: FitnessExperience.beginner,
            goalCategory: FitnessGoalCategory.maintainWeight,
          ),
        )
        ..profile.ownerUserId = fakeStepsOwner
        ..fitness.ownerUserId = fakeStepsOwner
        ..targets.ownerUserId = fakeStepsOwner;

  addTearDown(() async {
    dashboardRepo.dispose();
    session.dispose();
    await auth.changes.close();
  });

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
                    repository: auth,
                    sessionController: session,
                    child: MaterialApp(
                      theme: AppTheme.light,
                      builder: (context, child) => MediaQuery(
                        data: MediaQuery.of(
                          context,
                        ).copyWith(disableAnimations: true),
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
  );
}

Future<T> _withAndroidTargetPlatform<T>(Future<T> Function() body) async {
  final previousTargetPlatformOverride = debugDefaultTargetPlatformOverride;
  debugDefaultTargetPlatformOverride = TargetPlatform.android;
  try {
    return await body();
  } finally {
    debugDefaultTargetPlatformOverride = previousTargetPlatformOverride;
  }
}

void main() {
  const channel = MethodChannel(
    MethodChannelStepNotificationService.methodChannelName,
  );

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  testWidgets(
    'AppShell opens DailyStepsPage on cold-start consumePendingDestination and ignores duplicate routes',
    (tester) async {
      await _withAndroidTargetPlatform(() async {
        var consumeCalls = 0;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              if (call.method ==
                  MethodChannelStepNotificationService
                      .methodConsumePendingDestination) {
                consumeCalls++;
                return MethodChannelStepNotificationService
                    .destinationDailySteps;
              }
              return null;
            });

        await _pumpAppShell(
          tester,
          stepsRepository: FakeDailyStepsRepository(),
        );
        await tester.pumpAndSettle();

        expect(consumeCalls, 1);
        expect(find.byType(DailyStepsPage), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    },
  );

  testWidgets(
    'AppShell opens DailyStepsPage on warm-start onOpenDestination and suppresses duplicate pushes',
    (tester) async {
      await _withAndroidTargetPlatform(() async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async => null);

        await _pumpAppShell(
          tester,
          stepsRepository: FakeDailyStepsRepository(),
        );
        await tester.pumpAndSettle();
        expect(find.byType(DailyStepsPage), findsNothing);

        // Unrecognized destination does nothing.
        await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .handlePlatformMessage(
              MethodChannelStepNotificationService.methodChannelName,
              const StandardMethodCodec().encodeMethodCall(
                const MethodCall(
                  MethodChannelStepNotificationService.methodOnOpenDestination,
                  'unknown_destination',
                ),
              ),
              (_) {},
            );
        await tester.pumpAndSettle();
        expect(find.byType(DailyStepsPage), findsNothing);

        // Warm-start Daily Steps destination pushes once.
        await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .handlePlatformMessage(
              MethodChannelStepNotificationService.methodChannelName,
              const StandardMethodCodec().encodeMethodCall(
                const MethodCall(
                  MethodChannelStepNotificationService.methodOnOpenDestination,
                  MethodChannelStepNotificationService.destinationDailySteps,
                ),
              ),
              (_) {},
            );
        await tester.pumpAndSettle();
        expect(find.byType(DailyStepsPage), findsOneWidget);

        // Second event while DailyStepsPage is still open must not stack another route.
        await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .handlePlatformMessage(
              MethodChannelStepNotificationService.methodChannelName,
              const StandardMethodCodec().encodeMethodCall(
                const MethodCall(
                  MethodChannelStepNotificationService.methodOnOpenDestination,
                  MethodChannelStepNotificationService.destinationDailySteps,
                ),
              ),
              (_) {},
            );
        await tester.pumpAndSettle();
        expect(find.byType(DailyStepsPage), findsOneWidget);

        // Popping returns cleanly to AppShell instead of a duplicate DailyStepsPage.
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byType(DailyStepsPage), findsNothing);
        expect(tester.takeException(), isNull);
      });
    },
  );
}
