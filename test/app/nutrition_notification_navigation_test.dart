import 'dart:async';

import 'package:fittrack/app/fit_track_app.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/hydration/presentation/hydration_page.dart';
import 'package:fittrack/features/nutrition/domain/meal_entry.dart';
import 'package:fittrack/features/nutrition/domain/meal_repository.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_goals.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_goals_repository.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_reminder_settings.dart';
import 'package:fittrack/features/nutrition/presentation/daily_meals_page.dart';
import 'package:fittrack/features/nutrition/presentation/nutrition_page.dart';
import 'package:fittrack/features/nutrition/presentation/nutrition_reminder_controller.dart';
import 'package:fittrack/features/nutrition/presentation/nutrition_reminder_settings_page.dart';
import 'package:fittrack/features/profile/domain/fitness_profile.dart';
import 'package:fittrack/features/profile/domain/personal_profile.dart';
import 'package:fittrack/features/profile/domain/profile_data_result.dart';
import 'package:fittrack/features/profile/domain/profile_values.dart';
import 'package:fittrack/features/steps/data/method_channel_step_notification_service.dart';
import 'package:fittrack/features/steps/presentation/daily_steps_page.dart';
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

const _ownerA = '123e4567-e89b-42d3-a456-426614174011';
const _ownerB = '123e4567-e89b-42d3-a456-426614174012';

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

  group('Nutrition notification tap navigation', () {
    testWidgets(
      'cold-start tap with Dinner is deferred across auth and profile gate, then opens Nutrition Meals focused on Dinner without prompting permission',
      (tester) async {
        final restoreCompleter = Completer<AuthSession>();
        final auth = _DelayedRestoreAuthRepository(
          restoreCompleter: restoreCompleter,
        );
        final profiles = _completeProfilesFor(_ownerA)
          ..profile.loadOverride = const ProfileDataFailure(
            ProfileFailureKind.unavailable,
          );
        final nutritionRepo = FakeNutritionReminderRepository()
          ..pendingDestination = const NutritionNotificationDestination(
            destination: NutritionNotificationDestination.destinationNutrition,
            mealType: MealType.dinner,
          );
        final nutritionController = NutritionReminderController(
          repository: nutritionRepo,
        );

        addTearDown(() async {
          nutritionController.dispose();
          await auth.changes.close();
        });

        await tester.pumpWidget(
          FitTrackMotionScope(
            config: const FitTrackMotionConfig(reducedMotion: true),
            child: FitTrackApp(
              authRepository: auth,
              profileRepositories: profiles.bundle,
              mealRepository: _EmptyMealRepository(),
              nutritionGoalsRepository: _EmptyNutritionGoalsRepository(),
              nutritionReminderRepository: nutritionRepo,
              nutritionReminderController: nutritionController,
              appearancePreferenceRepository:
                  FakeAppearancePreferenceRepository(),
            ),
          ),
        );
        await tester.pump();

        expect(
          nutritionController.pendingDestination?.mealType,
          MealType.dinner,
        );
        expect(nutritionRepo.requestPermissionCalls, 0);

        restoreCompleter.complete(
          const AuthSession(AuthSessionStatus.authenticated, userId: _ownerA),
        );
        await _pumpSettledFrames(tester);

        expect(find.byKey(const Key('profile_gate_retry')), findsOneWidget);
        expect(
          nutritionController.pendingDestination?.mealType,
          MealType.dinner,
        );

        profiles.profile.loadOverride = null;
        await tester.tap(find.byKey(const Key('profile_gate_retry')));
        await _pumpSettledFrames(tester);

        final nutritionPage = tester.widget<NutritionPage>(
          find.byType(NutritionPage),
        );
        expect(nutritionPage.requestedSection, 2);
        expect(nutritionPage.requestedMealType, MealType.dinner);
        expect(find.byType(DailyMealsPage), findsOneWidget);
        expect(nutritionController.pendingDestination, isNull);
        expect(nutritionRepo.requestPermissionCalls, 0);
      },
    );

    testWidgets(
      'warm-start tap pops pushed settings route, switches to Nutrition Meals, handles null mealType, and preserves Steps/Hydration routing',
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

          addTearDown(() async {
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
                appearancePreferenceRepository:
                    FakeAppearancePreferenceRepository(),
              ),
            ),
          );
          await _pumpSettledFrames(tester);

          // Push a child route (Meal reminders settings) then trigger warm-start tap
          Navigator.of(tester.element(find.byType(NavigationBar))).push<void>(
            MaterialPageRoute<void>(
              builder: (_) => const NutritionReminderSettingsPage(),
            ),
          );
          await _pumpSettledFrames(tester);
          expect(find.byType(NutritionReminderSettingsPage), findsOneWidget);

          nutritionRepo.destinationHandler?.call(
            const NutritionNotificationDestination(
              destination:
                  NutritionNotificationDestination.destinationNutrition,
              mealType: null,
            ),
          );
          await _pumpSettledFrames(tester);
          await tester.pump(const Duration(milliseconds: 500));
          await tester.pump();

          expect(find.byType(NutritionReminderSettingsPage), findsNothing);
          final nutritionPage = tester.widget<NutritionPage>(
            find.byType(NutritionPage),
          );
          expect(nutritionPage.requestedSection, 2);
          expect(nutritionPage.requestedMealType, isNull);
          final firstRequestId = nutritionPage.navigationRequestId;

          // Duplicate identical tap while already pending/handled does not double-push
          await _pumpSettledFrames(tester);
          expect(
            tester
                .widget<NutritionPage>(find.byType(NutritionPage))
                .navigationRequestId,
            firstRequestId,
          );

          // Steps notification routing still opens DailyStepsPage cleanly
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
      'sign-out invalidates stale pending nutrition destination before another account signs in',
      (tester) async {
        final auth = FakeAuthRepository(
          initialStatus: AuthSessionStatus.authenticated,
          initialUserId: _ownerA,
        );
        final profiles = _completeProfilesFor(_ownerA);
        final nutritionRepo = FakeNutritionReminderRepository();
        final nutritionController = NutritionReminderController(
          repository: nutritionRepo,
        );

        addTearDown(() async {
          nutritionController.dispose();
          await auth.changes.close();
        });

        await tester.pumpWidget(
          FitTrackMotionScope(
            config: const FitTrackMotionConfig(reducedMotion: true),
            child: FitTrackApp(
              authRepository: auth,
              profileRepositories: profiles.bundle,
              mealRepository: _EmptyMealRepository(),
              nutritionGoalsRepository: _EmptyNutritionGoalsRepository(),
              nutritionReminderRepository: nutritionRepo,
              nutritionReminderController: nutritionController,
              appearancePreferenceRepository:
                  FakeAppearancePreferenceRepository(),
            ),
          ),
        );
        await _pumpSettledFrames(tester);

        await auth.signOut();
        await _pumpSettledFrames(tester);

        nutritionRepo.destinationHandler?.call(
          const NutritionNotificationDestination(
            destination: NutritionNotificationDestination.destinationNutrition,
            mealType: MealType.lunch,
          ),
        );
        await _pumpSettledFrames(tester);
        expect(nutritionController.pendingDestination, isNull);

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

        expect(nutritionController.pendingDestination, isNull);
        final nutritionPage = tester.widget<NutritionPage>(
          find.byType(NutritionPage, skipOffstage: false),
        );
        expect(nutritionPage.requestedSection, isNull);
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
