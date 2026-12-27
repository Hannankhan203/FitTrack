import 'package:fittrack/app/presentation/app_shell.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/auth/presentation/auth_repository_scope.dart';
import 'package:fittrack/features/home/domain/home_dashboard_repository.dart';
import 'package:fittrack/features/home/presentation/home_dashboard_repository_scope.dart';
import 'package:fittrack/features/home/presentation/home_page.dart';
import 'package:fittrack/features/hydration/presentation/hydration_repository_scope.dart';
import 'package:fittrack/features/nutrition/data/unavailable_food_repository.dart';
import 'package:fittrack/features/nutrition/presentation/food_repository_scope.dart';
import 'package:fittrack/features/profile/domain/fitness_profile.dart';
import 'package:fittrack/features/profile/domain/personal_profile.dart';
import 'package:fittrack/features/profile/domain/profile_values.dart';
import 'package:fittrack/features/profile/presentation/profile_repository_scope.dart';
import 'package:fittrack/features/steps/domain/daily_step_record.dart';
import 'package:fittrack/features/steps/domain/daily_steps_repository.dart';
import 'package:fittrack/features/steps/domain/step_goal.dart';
import 'package:fittrack/features/workouts/data/exercise_repository.dart';
import 'package:fittrack/features/workouts/presentation/exercise_repository_scope.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../fakes/fake_auth_repository.dart';
import '../../../fakes/fake_profile_repositories.dart';
import '../../hydration/support/fake_hydration_repository.dart';

const _owner = '123e4567-e89b-42d3-a456-426614174099';

Widget _reducedMotionApp(Widget child) => FitTrackMotionScope(
  config: const FitTrackMotionConfig(reducedMotion: true),
  child: child,
);

final class _CountingStepsRepository implements DailyStepsRepository {
  int getForDateCalls = 0;
  int listCalls = 0;
  int getGoalCalls = 0;

  @override
  Future<DailyStepsResult<DailyStepRecord?>> getForDate(
    DateTime calendarDate,
  ) async {
    getForDateCalls++;
    return const DailyStepsSuccess(null);
  }

  @override
  Future<DailyStepsResult<List<DailyStepRecord>>> list({
    required DateTime from,
    required DateTime through,
    DateTime? beforeDate,
    int limit = 30,
  }) async {
    listCalls++;
    return const DailyStepsSuccess([]);
  }

  @override
  Future<DailyStepsResult<StepGoal?>> getGoal() async {
    getGoalCalls++;
    return const DailyStepsSuccess(null);
  }

  @override
  Future<DailyStepsResult<DailyStepRecord>> create(
    DailyStepRecordDraft draft,
  ) => throw UnimplementedError();

  @override
  Future<DailyStepsResult<void>> delete(
    String id, {
    DateTime? expectedUpdatedAt,
  }) => throw UnimplementedError();

  @override
  Future<DailyStepsResult<DailyStepRecord>> saveForDate(
    DailyStepRecordDraft draft, {
    String? updateRecordId,
    DateTime? expectedUpdatedAt,
  }) => throw UnimplementedError();

  @override
  Future<DailyStepsResult<StepGoal>> saveGoal(StepGoalDraft draft) =>
      throw UnimplementedError();

  @override
  Future<DailyStepsResult<DailyStepRecord>> update(
    String id,
    DailyStepRecordDraft draft, {
    DateTime? expectedUpdatedAt,
  }) => throw UnimplementedError();
}

void main() {
  testWidgets(
    'Home loads daily data only and does not invoke weekly range loading on initial load or refresh',
    (tester) async {
      final steps = _CountingStepsRepository();
      final repository = HomeDashboardRepository(
        currentUserId: () => _owner,
        steps: steps,
      );
      addTearDown(repository.dispose);

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: HomePage(
                dashboardRepository: repository,
                onOpenWorkouts: () {},
                onOpenNutrition: () {},
                onOpenProgress: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(steps.getForDateCalls, 1);
      expect(steps.getGoalCalls, 1);
      expect(steps.listCalls, 0);

      await tester.tap(find.byKey(const Key('home_dashboard_refresh')));
      await tester.pumpAndSettle();

      expect(steps.getForDateCalls, 2);
      expect(steps.listCalls, 0);
      expect(find.text('Weekly activity'), findsNothing);
      expect(
        find.byKey(const Key('home_progress_snapshot_card')),
        findsNothing,
      );
      expect(find.byKey(const Key('home_open_progress')), findsNothing);
      expect(find.text('Progress & weekly trends'), findsNothing);
      expect(find.text('Quick actions'), findsNothing);
      expect(find.text('Today’s activity'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Home keeps all five Daily overview tiles and omits removed duplicate shortcuts across narrow light/dark layouts',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      for (final theme in [AppTheme.light, AppTheme.dark]) {
        for (final width in [320.0, 360.0]) {
          tester.view.physicalSize = Size(width, 760);
          final repository = HomeDashboardRepository(
            currentUserId: () => _owner,
            steps: _CountingStepsRepository(),
          );
          addTearDown(repository.dispose);

          await tester.pumpWidget(
            _reducedMotionApp(
              MaterialApp(
                theme: theme,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: const TextScaler.linear(1.5)),
                  child: child!,
                ),
                home: Scaffold(
                  body: HomePage(
                    dashboardRepository: repository,
                    onOpenWorkouts: () {},
                    onOpenNutrition: () {},
                    onOpenProgress: () {},
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('home_progress_snapshot_card')),
            findsNothing,
          );
          expect(find.byKey(const Key('home_open_progress')), findsNothing);
          expect(find.byKey(const Key('home_open_hydration')), findsNothing);
          expect(find.byKey(const Key('home_open_daily_steps')), findsNothing);
          expect(find.byKey(const Key('home_log_weight')), findsNothing);
          expect(find.byKey(const Key('home_open_workouts')), findsNothing);
          expect(find.byKey(const Key('home_open_nutrition')), findsNothing);
          expect(
            find.byKey(const Key('home_open_weight_management')),
            findsNothing,
          );
          expect(
            find.byKey(const Key('home_overview_workouts')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('home_overview_calories')),
            findsOneWidget,
          );
          expect(find.byKey(const Key('home_overview_water')), findsOneWidget);
          expect(find.byKey(const Key('home_overview_steps')), findsOneWidget);
          expect(find.byKey(const Key('home_overview_weight')), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
      }
    },
  );

  testWidgets(
    'AppShell retains the Progress bottom navigation destination while Home omits the footer card',
    (tester) async {
      tester.view.physicalSize = const Size(400, 840);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final steps = _CountingStepsRepository();
      final repository = HomeDashboardRepository(
        currentUserId: () => _owner,
        steps: steps,
      );
      final auth = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
        initialUserId: _owner,
      );
      final session = AuthSessionController(auth);
      await session.start();
      final hydration = FakeHydrationRepository();
      final profiles =
          FakeProfileRepositories(
              existingProfile: PersonalProfile(
                userId: _owner,
                fullName: 'Alex Morgan',
                preferredMeasurementUnit: MeasurementSystem.metric,
                heightCm: 180,
              ),
              existingFitnessProfile: FitnessProfile(
                userId: _owner,
                currentWeightKg: 75,
                preferredWeightUnit: WeightUnit.kg,
                activityLevel: ActivityLevel.moderatelyActive,
                experienceLevel: FitnessExperience.beginner,
                goalCategory: FitnessGoalCategory.maintainWeight,
              ),
            )
            ..profile.ownerUserId = _owner
            ..fitness.ownerUserId = _owner
            ..targets.ownerUserId = _owner;
      addTearDown(() async {
        repository.dispose();
        session.dispose();
        await auth.changes.close();
      });

      await tester.pumpWidget(
        _reducedMotionApp(
          HomeDashboardRepositoryScope(
            repository: repository,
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
      );
      await tester.pumpAndSettle();

      final navBarBefore = tester.widget<NavigationBar>(
        find.byKey(const Key('app_navigation_bar')),
      );
      expect(navBarBefore.selectedIndex, 0);
      expect(steps.getForDateCalls, 1);
      final appShellElementBefore = tester.element(find.byType(AppShell));
      expect(ModalRoute.of(appShellElementBefore)?.isCurrent, isTrue);

      expect(
        find.byKey(const Key('home_progress_snapshot_card')),
        findsNothing,
      );
      expect(find.byKey(const Key('home_open_progress')), findsNothing);

      final progressDestination = find.descendant(
        of: find.byKey(const Key('app_navigation_bar')),
        matching: find.text('Progress'),
      );
      await tester.tap(progressDestination);
      await tester.pumpAndSettle();

      final navBarAfter = tester.widget<NavigationBar>(
        find.byKey(const Key('app_navigation_bar')),
      );
      expect(navBarAfter.selectedIndex, 3);
      expect(find.byType(AppShell), findsOneWidget);
      final appShellElementAfter = tester.element(find.byType(AppShell));
      expect(ModalRoute.of(appShellElementAfter)?.isCurrent, isTrue);
      expect(Navigator.of(appShellElementAfter).canPop(), isFalse);
      expect(find.byType(SnackBar), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
