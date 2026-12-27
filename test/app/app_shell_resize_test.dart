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
import 'package:fittrack/features/progress/presentation/progress_page.dart';
import 'package:fittrack/features/steps/domain/daily_step_record.dart';
import 'package:fittrack/features/steps/domain/daily_steps_repository.dart';
import 'package:fittrack/features/steps/domain/step_goal.dart';
import 'package:fittrack/features/workouts/data/exercise_repository.dart';
import 'package:fittrack/features/workouts/domain/exercise.dart';
import 'package:fittrack/features/workouts/domain/exercise_category.dart';
import 'package:fittrack/features/workouts/domain/exercise_repository.dart';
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

  testWidgets(
    'AppShell propagates ExerciseDetailsPage result so unmodified custom visits do not refetch',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(760, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final steps = _CountingStepsRepository();
      final dashboardRepo = HomeDashboardRepository(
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
      final exercises = _ShellEditableExerciseRepository(
        initial: Exercise(
          id: '223e4567-e89b-42d3-a456-426614174071',
          name: 'Shell Custom Lift',
          categoryId: 'chest',
          description: 'Custom exercise for AppShell propagation check.',
          instructions: const ['Set up safely.', 'Move with control.'],
          primaryMuscles: const ['Chest'],
          difficulty: ExerciseDifficulty.beginner,
          type: ExerciseType.strength,
          source: ExerciseSource.custom,
          ownerUserId: _owner,
        ),
      );
      addTearDown(() async {
        dashboardRepo.dispose();
        session.dispose();
        await auth.changes.close();
      });

      await tester.pumpWidget(
        _reducedMotionApp(
          HomeDashboardRepositoryScope(
            repository: dashboardRepo,
            child: HydrationRepositoryScope(
              entries: hydration.entryRepository,
              goals: hydration.goalRepository,
              child: FoodRepositoryScope(
                repository: const UnavailableFoodRepository(),
                child: ExerciseRepositoryScope(
                  repository: exercises,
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

      final navBar = find.byKey(const Key('app_navigation_bar'));
      await tester.tap(
        find.descendant(of: navBar, matching: find.text('Workouts')),
      );
      await tester.pumpAndSettle();
      // Initial IndexedStack mount plus Workouts tab-entry refresh produce 2 calls.
      final callsBeforeDetails = exercises.customCalls;
      expect(callsBeforeDetails, 2);

      await tester.enterText(
        find.byKey(const Key('exercise_search_field')),
        'Shell ',
      );
      await tester.pumpAndSettle();
      final itemFinder = find.byKey(
        const Key('exercise_item_223e4567-e89b-42d3-a456-426614174071'),
      );
      expect(find.text('Shell Custom Lift'), findsOneWidget);

      // 1. Unmodified visit pops null -> AppShell does not trigger a refetch.
      await tester.tap(itemFinder);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('exercise_details_name')), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(exercises.customCalls, callsBeforeDetails);
      expect(find.text('Shell Custom Lift'), findsOneWidget);

      // 2. Editing and navigating back pops true -> triggers refresh.
      await tester.tap(itemFinder);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('edit_custom_exercise')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('custom_exercise_name')),
        'Shell Edited Lift',
      );
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      final formScrollView = find.byKey(const Key('exercise_form_scroll'));
      final formScrollable = find.descendant(
        of: formScrollView,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Scrollable &&
              widget.axisDirection == AxisDirection.down,
        ),
      );
      final saveButton = find.byKey(const Key('custom_exercise_save'));
      await tester.scrollUntilVisible(
        saveButton,
        200,
        scrollable: formScrollable.first,
      );
      await tester.pumpAndSettle();
      await tester.tap(saveButton);
      await tester.pumpAndSettle();
      expect(find.text('Shell Edited Lift'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(exercises.customCalls, callsBeforeDetails + 1);
      expect(find.text('Shell Edited Lift'), findsOneWidget);

      // 3. Deleting pops true -> triggers refresh.
      await tester.tap(itemFinder);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('delete_custom_exercise')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm_delete_custom_exercise')));
      await tester.pumpAndSettle();
      expect(exercises.customCalls, callsBeforeDetails + 2);
      expect(find.text('Shell Edited Lift'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}

final class _ShellEditableExerciseRepository implements ExerciseRepository {
  _ShellEditableExerciseRepository({required Exercise initial})
    : current = initial;

  Exercise? current;
  int customCalls = 0;

  @override
  bool get canManageCustomExercises => true;

  @override
  bool canManageExercise(Exercise exercise) =>
      exercise.source == ExerciseSource.custom &&
      exercise.ownerUserId == _owner;

  @override
  List<ExerciseCategory> get categories =>
      const LocalExerciseRepository().categories;

  @override
  List<Exercise> getAllBuiltInExercises() =>
      const LocalExerciseRepository().getAllBuiltInExercises();

  @override
  List<Exercise> getBuiltInExercisesByCategory(String categoryId) =>
      const LocalExerciseRepository().getBuiltInExercisesByCategory(categoryId);

  @override
  Exercise? getBuiltInExerciseById(String exerciseId) =>
      const LocalExerciseRepository().getBuiltInExerciseById(exerciseId);

  @override
  Future<ExerciseRepositoryResult<Exercise?>> getExerciseById(
    String exerciseId,
  ) async {
    final value = current;
    return ExerciseRepositorySuccess(value?.id == exerciseId ? value : null);
  }

  @override
  Future<ExerciseRepositoryResult<List<Exercise>>> getCustomExercises() async {
    customCalls++;
    return ExerciseRepositorySuccess(current == null ? const [] : [current!]);
  }

  @override
  Future<ExerciseRepositoryResult<Exercise>> createCustomExercise(
    ExerciseDraft draft,
  ) async => const ExerciseRepositoryFailure(
    ExerciseRepositoryFailureKind.unavailable,
  );

  @override
  Future<ExerciseRepositoryResult<Exercise>> updateCustomExercise(
    Exercise exercise,
  ) async {
    current = exercise;
    return ExerciseRepositorySuccess(exercise);
  }

  @override
  Future<ExerciseRepositoryResult<void>> deleteCustomExercise(String id) async {
    if (current?.id == id) current = null;
    return const ExerciseRepositorySuccess(null);
  }
}
