import 'dart:async';

import 'package:fittrack/app/fit_track_app.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/hydration/data/method_channel_hydration_reminder_service.dart';
import 'package:fittrack/features/hydration/presentation/hydration_page.dart';
import 'package:fittrack/features/hydration/presentation/hydration_reminder_controller.dart';
import 'package:fittrack/features/profile/domain/fitness_profile.dart';
import 'package:fittrack/features/profile/domain/personal_profile.dart';
import 'package:fittrack/features/profile/domain/profile_data_result.dart';
import 'package:fittrack/features/profile/domain/profile_values.dart';
import 'package:fittrack/features/profile/presentation/profile_onboarding_page.dart';
import 'package:fittrack/features/steps/data/method_channel_step_notification_service.dart';
import 'package:fittrack/features/steps/presentation/daily_steps_page.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fakes/fake_appearance_preference_repository.dart';
import '../fakes/fake_auth_repository.dart';
import '../fakes/fake_notification_preferences_repository.dart';
import '../fakes/fake_profile_repositories.dart';
import '../features/hydration/support/fake_hydration_reminder_repository.dart';
import '../features/hydration/support/fake_hydration_repository.dart';
import '../features/steps/support/fake_daily_steps_repository.dart';

const _ownerA = '123e4567-e89b-42d3-a456-426614174001';
const _ownerB = '123e4567-e89b-42d3-a456-426614174002';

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

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(stepChannel, null);
  });

  group('Hydration notification tap navigation', () {
    testWidgets(
      'cold-start tap is deferred across auth initialization and profile loading, then opens HydrationPage (not dashboard) without prompting permission',
      (tester) async {
        final restoreCompleter = Completer<AuthSession>();
        final auth = _DelayedRestoreAuthRepository(
          restoreCompleter: restoreCompleter,
        );
        final profiles = _completeProfilesFor(_ownerA)
          ..profile.loadOverride = const ProfileDataFailure(
            ProfileFailureKind.unavailable,
          );
        final hydration = FakeHydrationRepository();
        final reminderRepo = FakeHydrationReminderRepository()
          ..pendingDestination =
              MethodChannelHydrationReminderService.destinationHydration;
        final controller = HydrationReminderController(
          reminderRepository: reminderRepo,
          entryRepository: hydration.entryRepository,
          goalRepository: hydration.goalRepository,
        );
        final appearance = FakeAppearancePreferenceRepository();
        final notifications = FakeNotificationPreferencesRepository();

        addTearDown(() async {
          controller.dispose();
          await auth.changes.close();
        });

        await tester.pumpWidget(
          FitTrackMotionScope(
            config: const FitTrackMotionConfig(reducedMotion: true),
            child: FitTrackApp(
              authRepository: auth,
              profileRepositories: profiles.bundle,
              hydrationEntryRepository: hydration.entryRepository,
              hydrationGoalRepository: hydration.goalRepository,
              hydrationReminderRepository: reminderRepo,
              hydrationReminderController: controller,
              appearancePreferenceRepository: appearance,
              notificationPreferencesRepository: notifications,
            ),
          ),
        );
        await tester.pump();

        // Destination captured while session is initializing; not navigated yet.
        expect(
          controller.pendingDestination,
          MethodChannelHydrationReminderService.destinationHydration,
        );
        expect(find.byType(HydrationPage), findsNothing);
        expect(reminderRepo.requestPermissionCalls, 0);

        // Auth finishes, but profile gate has an initial transient error before AppShell.
        restoreCompleter.complete(
          const AuthSession(AuthSessionStatus.authenticated, userId: _ownerA),
        );
        await _pumpSettledFrames(tester);

        expect(find.byKey(const Key('profile_gate_retry')), findsOneWidget);
        expect(find.byType(HydrationPage), findsNothing);
        expect(
          controller.pendingDestination,
          MethodChannelHydrationReminderService.destinationHydration,
        );

        // Profile loads successfully -> AppShell mounts -> HydrationPage opens automatically.
        profiles.profile.loadOverride = null;
        await tester.tap(find.byKey(const Key('profile_gate_retry')));
        await _pumpSettledFrames(tester);

        expect(find.byType(HydrationPage), findsOneWidget);
        expect(controller.pendingDestination, isNull);
        expect(reminderRepo.requestPermissionCalls, 0);
      },
    );

    testWidgets(
      'incomplete profile holds pending destination through ProfileOnboardingPage until onboarding finishes',
      (tester) async {
        final auth = FakeAuthRepository(
          initialStatus: AuthSessionStatus.authenticated,
          initialUserId: _ownerA,
        );
        final profiles = FakeProfileRepositories()
          ..profile.ownerUserId = _ownerA
          ..fitness.ownerUserId = _ownerA
          ..targets.ownerUserId = _ownerA;
        final hydration = FakeHydrationRepository();
        final reminderRepo = FakeHydrationReminderRepository()
          ..pendingDestination =
              MethodChannelHydrationReminderService.destinationHydration;
        final controller = HydrationReminderController(
          reminderRepository: reminderRepo,
          entryRepository: hydration.entryRepository,
          goalRepository: hydration.goalRepository,
        );

        addTearDown(() async {
          controller.dispose();
          await auth.changes.close();
        });

        await tester.pumpWidget(
          FitTrackMotionScope(
            config: const FitTrackMotionConfig(reducedMotion: true),
            child: FitTrackApp(
              authRepository: auth,
              profileRepositories: profiles.bundle,
              hydrationEntryRepository: hydration.entryRepository,
              hydrationGoalRepository: hydration.goalRepository,
              hydrationReminderRepository: reminderRepo,
              hydrationReminderController: controller,
              appearancePreferenceRepository:
                  FakeAppearancePreferenceRepository(),
              notificationPreferencesRepository:
                  FakeNotificationPreferencesRepository(),
            ),
          ),
        );
        await _pumpSettledFrames(tester);

        // User is in onboarding; HydrationPage must not bypass ProfileCompletionGate.
        expect(find.byType(ProfileOnboardingPage), findsOneWidget);
        expect(find.byType(HydrationPage), findsNothing);
        expect(
          controller.pendingDestination,
          MethodChannelHydrationReminderService.destinationHydration,
        );

        // Completing onboarding transitions to AppShell, which opens HydrationPage cleanly.
        final onboarding = tester.widget<ProfileOnboardingPage>(
          find.byType(ProfileOnboardingPage),
        );
        onboarding.onCompleted();
        await _pumpSettledFrames(tester);

        expect(find.byType(HydrationPage), findsOneWidget);
        expect(controller.pendingDestination, isNull);
      },
    );

    testWidgets(
      'warm-start opens HydrationPage once, avoids duplicate stacking when opened from notification or HomePage, and leaves daily_steps routing untouched',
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
          final reminderRepo = FakeHydrationReminderRepository();
          final controller = HydrationReminderController(
            reminderRepository: reminderRepo,
            entryRepository: hydration.entryRepository,
            goalRepository: hydration.goalRepository,
          );

          addTearDown(() async {
            controller.dispose();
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
                hydrationReminderRepository: reminderRepo,
                hydrationReminderController: controller,
                appearancePreferenceRepository:
                    FakeAppearancePreferenceRepository(),
                notificationPreferencesRepository:
                    FakeNotificationPreferencesRepository(),
              ),
            ),
          );
          await _pumpSettledFrames(tester);
          expect(find.byType(HydrationPage), findsNothing);

          // Warm-start tap opens HydrationPage once.
          reminderRepo.emitWarmDestination(
            MethodChannelHydrationReminderService.destinationHydration,
          );
          await _pumpSettledFrames(tester);
          expect(find.byType(HydrationPage), findsOneWidget);

          // Duplicate warm-start tap while HydrationPage is open must not stack another route.
          reminderRepo.emitWarmDestination(
            MethodChannelHydrationReminderService.destinationHydration,
          );
          await _pumpSettledFrames(tester);
          expect(find.byType(HydrationPage), findsOneWidget);

          // Single pop returns directly to AppShell.
          await tester.binding.handlePopRoute();
          await _pumpSettledFrames(tester);
          expect(find.byType(HydrationPage), findsNothing);

          // Open HydrationPage manually via HomePage, then fire warm-start tap -> no duplicate push.
          await tester.ensureVisible(
            find.byKey(const Key('home_open_hydration')),
          );
          await tester.tap(find.byKey(const Key('home_open_hydration')));
          await _pumpSettledFrames(tester);
          expect(find.byType(HydrationPage), findsOneWidget);

          reminderRepo.emitWarmDestination(
            MethodChannelHydrationReminderService.destinationHydration,
          );
          await _pumpSettledFrames(tester);
          expect(find.byType(HydrationPage), findsOneWidget);

          await tester.binding.handlePopRoute();
          await _pumpSettledFrames(tester);
          expect(find.byType(HydrationPage), findsNothing);

          // Existing step notification navigation continues working independently.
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
          expect(find.byType(HydrationPage), findsNothing);
        } finally {
          debugDefaultTargetPlatformOverride = previousPlatform;
        }
      },
    );

    testWidgets(
      'sign-out and account switching invalidate stale pending notification destinations',
      (tester) async {
        final auth = FakeAuthRepository(
          initialStatus: AuthSessionStatus.authenticated,
          initialUserId: _ownerA,
        );
        final profiles = _completeProfilesFor(_ownerA);
        final hydration = FakeHydrationRepository();
        final reminderRepo = FakeHydrationReminderRepository();
        final controller = HydrationReminderController(
          reminderRepository: reminderRepo,
          entryRepository: hydration.entryRepository,
          goalRepository: hydration.goalRepository,
        );

        addTearDown(() async {
          controller.dispose();
          await auth.changes.close();
        });

        await tester.pumpWidget(
          FitTrackMotionScope(
            config: const FitTrackMotionConfig(reducedMotion: true),
            child: FitTrackApp(
              authRepository: auth,
              profileRepositories: profiles.bundle,
              hydrationEntryRepository: hydration.entryRepository,
              hydrationGoalRepository: hydration.goalRepository,
              hydrationReminderRepository: reminderRepo,
              hydrationReminderController: controller,
              appearancePreferenceRepository:
                  FakeAppearancePreferenceRepository(),
              notificationPreferencesRepository:
                  FakeNotificationPreferencesRepository(),
            ),
          ),
        );
        await _pumpSettledFrames(tester);

        // Sign out clears any buffered or arriving destination before subsequent login.
        await auth.signOut();
        await _pumpSettledFrames(tester);

        reminderRepo.emitWarmDestination(
          MethodChannelHydrationReminderService.destinationHydration,
        );
        await _pumpSettledFrames(tester);
        expect(controller.pendingDestination, isNull);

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

        // Must land on AppShell, NOT auto-open HydrationPage from stale signed-out tap.
        expect(find.byType(HydrationPage), findsNothing);
      },
    );
  });
}
