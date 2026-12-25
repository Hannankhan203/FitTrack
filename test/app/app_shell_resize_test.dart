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
import 'package:fittrack/features/nutrition/data/built_in_food_catalog.dart';
import 'package:fittrack/features/nutrition/presentation/food_repository_scope.dart';
import 'package:fittrack/features/profile/domain/fitness_profile.dart';
import 'package:fittrack/features/profile/domain/personal_profile.dart';
import 'package:fittrack/features/profile/domain/profile_values.dart';
import 'package:fittrack/features/profile/presentation/profile_repository_scope.dart';
import 'package:fittrack/features/progress/presentation/progress_page.dart';
import 'package:fittrack/features/steps/domain/daily_step_record.dart';
import 'package:fittrack/features/steps/domain/daily_steps_repository.dart';
import 'package:fittrack/features/steps/domain/step_goal.dart';
import 'package:fittrack/features/workouts/data/exercise_repository.dart';
import 'package:fittrack/features/workouts/presentation/exercise_repository_scope.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fakes/fake_auth_repository.dart';
import '../fakes/fake_profile_repositories.dart';
import '../features/hydration/support/fake_hydration_repository.dart';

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
    'AppShell preserves page state, selected tab, scroll offset, and cached loads across 840px resize',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(760, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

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
                repository: const BuiltInFoodRepository(),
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

      // Switch to Progress tab (index 3) via NavigationBar below 840px.
      final navBarInitial = find.byKey(const Key('app_navigation_bar'));
      expect(navBarInitial, findsOneWidget);
      expect(find.byKey(const Key('app_navigation_rail')), findsNothing);
      await tester.tap(
        find.descendant(of: navBarInitial, matching: find.text('Progress')),
      );
      await tester.pumpAndSettle();

      expect(tester.widget<NavigationBar>(navBarInitial).selectedIndex, 3);

      final homeStateBefore = tester.state(
        find.byType(HomePage, skipOffstage: false),
      );
      final progressStateBefore = tester.state(
        find.byType(ProgressPage, skipOffstage: false),
      );
      final listCallsBeforeResize = steps.listCalls;

      final progressList = find.byKey(const Key('progress_analytics_list'));
      double scrollOffsetBefore = 0;
      if (progressList.evaluate().isNotEmpty) {
        final scrollable = tester.state<ScrollableState>(
          find
              .descendant(of: progressList, matching: find.byType(Scrollable))
              .first,
        );
        if (scrollable.position.maxScrollExtent > 0) {
          await tester.drag(progressList, const Offset(0, -240));
          await tester.pumpAndSettle();
          scrollOffsetBefore = scrollable.position.pixels;
          expect(scrollOffsetBefore, greaterThan(0));
        }
      }

      // Grow past 840px to switch from NavigationBar to NavigationRail.
      await tester.binding.setSurfaceSize(const Size(1024, 800));
      await tester.pumpAndSettle();

      final navRail = find.byKey(const Key('app_navigation_rail'));
      expect(navRail, findsOneWidget);
      expect(find.byKey(const Key('app_navigation_bar')), findsNothing);
      expect(tester.widget<NavigationRail>(navRail).selectedIndex, 3);
      expect(
        identical(
          homeStateBefore,
          tester.state(find.byType(HomePage, skipOffstage: false)),
        ),
        isTrue,
      );
      expect(
        identical(
          progressStateBefore,
          tester.state(find.byType(ProgressPage, skipOffstage: false)),
        ),
        isTrue,
      );
      expect(steps.listCalls, listCallsBeforeResize);
      if (scrollOffsetBefore > 0) {
        final scrollable = tester.state<ScrollableState>(
          find
              .descendant(of: progressList, matching: find.byType(Scrollable))
              .first,
        );
        expect(scrollable.position.pixels, closeTo(scrollOffsetBefore, 0.5));
      }
      expect(tester.takeException(), isNull);

      // Shrink back below 840px to return to NavigationBar.
      await tester.binding.setSurfaceSize(const Size(760, 800));
      await tester.pumpAndSettle();

      final navBarAfter = find.byKey(const Key('app_navigation_bar'));
      expect(navBarAfter, findsOneWidget);
      expect(find.byKey(const Key('app_navigation_rail')), findsNothing);
      expect(tester.widget<NavigationBar>(navBarAfter).selectedIndex, 3);
      expect(
        identical(
          homeStateBefore,
          tester.state(find.byType(HomePage, skipOffstage: false)),
        ),
        isTrue,
      );
      expect(
        identical(
          progressStateBefore,
          tester.state(find.byType(ProgressPage, skipOffstage: false)),
        ),
        isTrue,
      );
      expect(steps.listCalls, listCallsBeforeResize);
      if (scrollOffsetBefore > 0) {
        final scrollable = tester.state<ScrollableState>(
          find
              .descendant(of: progressList, matching: find.byType(Scrollable))
              .first,
        );
        expect(scrollable.position.pixels, closeTo(scrollOffsetBefore, 0.5));
      }
      expect(tester.takeException(), isNull);
    },
  );
}
