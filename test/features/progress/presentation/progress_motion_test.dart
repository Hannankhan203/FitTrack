import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/features/auth/domain/auth_repository.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/auth/domain/registration.dart';
import 'package:fittrack/features/auth/presentation/auth_repository_scope.dart';
import 'package:fittrack/features/home/domain/home_dashboard_repository.dart';
import 'package:fittrack/features/progress/domain/weekly_progress_analytics.dart';
import 'package:fittrack/features/progress/presentation/progress_activity_history_section.dart';
import 'package:fittrack/features/progress/presentation/progress_page.dart';
import 'package:fittrack/features/progress/presentation/progress_timeline_chart.dart';
import 'package:fittrack/features/cardio/domain/cardio_activity.dart';
import 'package:fittrack/features/cardio/domain/cardio_activity_repository.dart';
import 'package:fittrack/features/cardio/domain/cardio_analytics.dart';
import 'package:fittrack/features/cardio/presentation/cardio_activity_details_page.dart';
import 'package:fittrack/features/cardio/presentation/cardio_repository_scope.dart';
import 'package:fittrack/core/motion/fit_track_entrance.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_colors.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/core/theme/app_typography.dart';
import 'package:fittrack/features/hydration/domain/hydration_entry.dart';
import 'package:fittrack/features/hydration/domain/hydration_goal.dart';
import 'package:fittrack/features/hydration/domain/hydration_repository.dart';
import 'package:fittrack/features/hydration/presentation/hydration_goal_form_page.dart';
import 'package:fittrack/features/hydration/presentation/hydration_page.dart';
import 'package:fittrack/features/hydration/presentation/hydration_repository_scope.dart';
import 'package:fittrack/features/steps/domain/daily_step_record.dart';
import 'package:fittrack/features/steps/domain/daily_steps_repository.dart';
import 'package:fittrack/features/steps/domain/daily_steps_values.dart';
import 'package:fittrack/features/steps/domain/step_goal.dart';

import '../../hydration/support/fake_hydration_repository.dart';
import '../../steps/support/fake_daily_steps_repository.dart';

import '../../cardio/support/fake_cardio_activity_repository.dart';

import 'package:fittrack/features/nutrition/domain/food_nutrition.dart';
import 'package:fittrack/features/nutrition/domain/meal_entry.dart';
import 'package:fittrack/features/nutrition/domain/meal_repository.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_goals.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_goals_repository.dart';
import 'package:fittrack/features/profile/domain/fitness_profile.dart';
import 'package:fittrack/features/profile/domain/fitness_profile_repository.dart';
import 'package:fittrack/features/profile/domain/fitness_targets.dart';
import 'package:fittrack/features/profile/domain/fitness_targets_repository.dart';
import 'package:fittrack/features/profile/domain/personal_profile.dart';
import 'package:fittrack/features/profile/domain/profile_data_repositories.dart';
import 'package:fittrack/features/profile/domain/profile_data_result.dart';
import 'package:fittrack/features/profile/domain/profile_repository.dart';
import 'package:fittrack/features/profile/domain/profile_values.dart';
import 'package:fittrack/features/profile/presentation/profile_repository_scope.dart';
import 'package:fittrack/features/weight/domain/weight_goal.dart';
import 'package:fittrack/features/weight/domain/weight_record.dart';
import 'package:fittrack/features/weight/domain/weight_repository.dart';
import 'package:fittrack/features/weight/presentation/weight_progress_summary_card.dart';
import 'package:fittrack/features/workouts/data/exercise_repository.dart';
import 'package:fittrack/features/workouts/domain/exercise.dart';
import 'package:fittrack/features/workouts/domain/workout_models.dart';
import 'package:fittrack/features/workouts/domain/workout_repositories.dart';
import 'package:fittrack/features/workouts/presentation/workout_history_page.dart';
import 'package:fittrack/features/progress_photos/domain/progress_photo.dart';
import 'package:fittrack/features/progress_photos/domain/progress_photo_repository.dart';
import 'package:fittrack/features/progress_photos/presentation/progress_photo_repository_scope.dart';
import 'package:fittrack/features/progress_photos/presentation/progress_photo_section.dart';
import 'package:fittrack/features/workouts/presentation/workout_repository_scope.dart';
import 'package:fittrack/shared/widgets/app_card.dart';

const owner = '123e4567-e89b-42d3-a456-426614174000';
const session = '123e4567-e89b-42d3-a456-426614174010';
const entry = '123e4567-e89b-42d3-a456-426614174020';
const setId = '123e4567-e89b-42d3-a456-426614174030';
final started = DateTime.utc(2026, 12, 1, 10);

class _Analytics implements WorkoutAnalyticsRepository {
  _Analytics(this.records);
  List<WorkoutAnalyticsRecord> records;
  bool fail = false;
  bool throwOnAnalytics = false;
  DateTime? from, through;
  int calls = 0;
  bool isPartial = false;
  Completer<void>? analyticsGate;
  @override
  Future<WorkoutResult<WorkoutAnalyticsData>> analytics({
    DateTime? from,
    DateTime? through,
  }) async {
    calls++;
    this.from = from;
    this.through = through;
    if (analyticsGate != null) {
      await analyticsGate!.future;
    }
    if (throwOnAnalytics) throw Exception('test repository failure');
    return fail
        ? const WorkoutFailure(WorkoutFailureKind.unavailable)
        : WorkoutSuccess(
            WorkoutAnalyticsData(records: records, isPartial: isPartial),
          );
  }
}

class _ProgressAuthRepository implements AuthRepository {
  _ProgressAuthRepository(this.events, {this.initialUserId = 'progress-user'});
  final Stream<AuthSession> events;
  final String initialUserId;
  @override
  Stream<AuthSession> get authStateChanges => events;
  @override
  Future<AuthSession> restoreSession() async =>
      AuthSession(AuthSessionStatus.authenticated, userId: initialUserId);
  @override
  Future<RegistrationResult> register(RegistrationRequest request) async =>
      const RegistrationSuccess(RegistrationStatus.emailConfirmationRequired);
  @override
  Future<AuthOperationResult> signInWithPassword(
    String email,
    String password,
  ) async => const AuthOperationSuccess();
  @override
  Future<AuthOperationResult> signOut() async => const AuthOperationSuccess();
  @override
  Future<AuthOperationResult> sendPasswordRecovery(
    String email,
    String redirectTo,
  ) async => const AuthOperationSuccess();
  @override
  Future<AuthOperationResult> updatePassword(String password) async =>
      const AuthOperationSuccess();
  @override
  Future<AuthOperationResult> changeSignedInPassword({
    required String expectedUserId,
    required String currentPassword,
    required String newPassword,
  }) async => const AuthOperationSuccess();
  @override
  Future<AuthAccountResult> getAccountProfile() async =>
      const AuthAccountLoaded(AuthAccountProfile(email: null, fullName: null));
  @override
  Future<AuthOperationResult> updateDisplayName(String fullName) async =>
      const AuthOperationSuccess();
}

WorkoutAnalyticsRecord _record(Exercise exercise, {DateTime? date}) {
  final workoutStarted = date ?? started;
  final workout = WorkoutSession(
    id: session,
    ownerId: owner,
    name: 'Push day',
    startedAt: workoutStarted,
    completedAt: workoutStarted.add(const Duration(minutes: 45)),
    status: WorkoutSessionStatus.completed,
    notes: null,
  );
  final workoutExercise = WorkoutSessionExercise(
    id: entry,
    sessionId: session,
    exercise: WorkoutExerciseReference(
      exerciseId: exercise.id,
      isCustom: false,
    ),
    order: 1,
    plannedSets: 3,
    targetRepetitions: 8,
    targetWeightKg: 50,
  );
  final set = WorkoutSet(
    id: setId,
    ownerId: owner,
    sessionExerciseId: entry,
    setNumber: 1,
    repetitions: 8,
    weightKg: 50,
    isCompleted: true,
    createdAt: workoutStarted,
    updatedAt: workoutStarted,
  );
  return WorkoutAnalyticsRecord(
    session: workout,
    exercise: workoutExercise,
    set: set,
    categoryId: exercise.categoryId,
  );
}

void main() {
  testWidgets('missing workout service shows its safe unavailable state', (
    tester,
  ) async {
    await tester.pumpWidget(
      _reducedMotionApp(
        const MaterialApp(home: Scaffold(body: ProgressPage())),
      ),
    );
    await tester.pumpAndSettle();
    await _jumpToProgressSection(tester, 'Workouts');

    expect(
      find.text(
        'Workout analytics require an available signed-in workout service.',
      ),
      findsOneWidget,
    );
    expect(find.byKey(const Key('retry_workout_analytics')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sign-out clears retained analytics and sign-in reloads them', (
    tester,
  ) async {
    final events = StreamController<AuthSession>.broadcast();
    final authRepository = _ProgressAuthRepository(events.stream);
    final controller = AuthSessionController(authRepository);
    await controller.start();
    final exercises = const LocalExerciseRepository();
    final workoutRepository = _Analytics([
      _record(
        exercises.getAllBuiltInExercises().first,
        date: DateTime.now().subtract(const Duration(days: 1)),
      ),
    ]);
    await tester.pumpWidget(
      _reducedMotionApp(
        MaterialApp(
          home: Scaffold(
            body: AuthRepositoryScope(
              repository: authRepository,
              sessionController: controller,
              child: ProgressPage(
                repository: workoutRepository,
                exercises: exercises,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(workoutRepository.calls, 1);
    await _jumpToProgressSection(tester, 'Workouts');
    expect(find.text('Completed workouts'), findsOneWidget);

    events.add(const AuthSession(AuthSessionStatus.unauthenticated));
    await tester.pumpAndSettle();
    expect(find.text('Completed workouts'), findsNothing);

    events.add(
      const AuthSession(
        AuthSessionStatus.authenticated,
        userId: 'progress-user',
      ),
    );
    await tester.pumpAndSettle();
    expect(workoutRepository.calls, 2);
    await _jumpToProgressSection(tester, 'Workouts');
    expect(find.text('Completed workouts'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
    await events.close();
  });

  testWidgets('repeated hydration page stops safely and exposes partial totals', (
    tester,
  ) async {
    final hydration = FakeHydrationRepository();
    final now = DateTime.now();
    final today = DateTime.utc(now.year, now.month, now.day);
    final page = List.generate(100, (index) {
      final id = 100 - index;
      return HydrationEntry(
        id: '123e4567-e89b-42d3-a456-426614174${id.toString().padLeft(3, '0')}',
        userId: hydrationUiOwner,
        amountMl: 10,
        consumedDate: today,
        consumedAt: DateTime.utc(now.year, now.month, now.day, 12),
        createdAt: hydrationUiNow,
        updatedAt: hydrationUiNow,
      );
    });
    hydration.historyPageOverride = (_, _, _) => page;

    await tester.pumpWidget(
      _reducedMotionApp(
        MaterialApp(
          home: Scaffold(
            body: HydrationRepositoryScope(
              entries: hydration.entryRepository,
              goals: hydration.goalRepository,
              child: ProgressPage(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(hydration.historyCalls, 2);
    await _jumpToProgressSection(tester, 'Daily activity');
    expect(find.byKey(const Key('progress_hydration_partial')), findsOneWidget);
    final totalIntakeItem = find.byKey(const Key('hydration_summary_total'));
    expect(
      find.descendant(of: totalIntakeItem, matching: find.text('1,000 ml')),
      findsOneWidget,
    );
  });

  testWidgets(
    'Progress includes persisted hydration summary and daily details',
    (tester) async {
      final hydration = FakeHydrationRepository();
      final now = DateTime.now();
      final todayKey = DateTime.utc(
        now.year,
        now.month,
        now.day,
      ).toIso8601String();
      hydration.goal = HydrationGoal(
        userId: hydrationUiOwner,
        targetMl: 500,
        createdAt: hydrationUiNow,
        updatedAt: hydrationUiNow,
      );
      hydration.records.add(
        HydrationEntry(
          id: '123e4567-e89b-42d3-a456-426614174041',
          userId: hydrationUiOwner,
          amountMl: 650,
          consumedDate: now,
          consumedAt: hydrationUiNow,
          createdAt: hydrationUiNow,
          updatedAt: hydrationUiNow,
        ),
      );
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            home: Scaffold(
              body: HydrationRepositoryScope(
                entries: hydration.entryRepository,
                goals: hydration.goalRepository,
                child: ProgressPage(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _jumpToProgressSection(tester, 'Daily activity');
      expect(find.text('Hydration progress'), findsOneWidget);
      final totalIntakeItem = find.byKey(const Key('hydration_summary_total'));
      expect(
        find.descendant(of: totalIntakeItem, matching: find.text('650 ml')),
        findsOneWidget,
      );
      expect(
        find.text('Met current goal on 1 of 1 recorded day.'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<Text>(
              find.byKey(const Key('progress_hydration_over_target_note')),
            )
            .data,
        '1 recorded day exceeded the current goal.',
      );
      expect(
        tester
            .widget<Text>(
              find.byKey(const Key('progress_hydration_goal_context')),
            )
            .data,
        'Current daily goal: 500 ml.',
      );
      expect(find.textContaining('not stored'), findsNothing);
      expect(find.text('Below current goal'), findsOneWidget);
      expect(find.text('Current goal met'), findsOneWidget);
      expect(find.text('Recent recorded days'), findsNothing);
      expect(find.byKey(Key('progress_hydration_day_$todayKey')), findsNothing);
    },
  );

  testWidgets(
    'Hydration chart legend matches dataBlue bars and section icon wells use primaryContainer across light and dark themes',
    (tester) async {
      final hydration = FakeHydrationRepository();
      final now = DateTime.now();
      hydration.goal = HydrationGoal(
        userId: hydrationUiOwner,
        targetMl: 2000,
        createdAt: hydrationUiNow,
        updatedAt: hydrationUiNow,
      );
      hydration.records.add(
        HydrationEntry(
          id: '123e4567-e89b-42d3-a456-426614174099',
          userId: hydrationUiOwner,
          amountMl: 750,
          consumedDate: now,
          consumedAt: hydrationUiNow,
          createdAt: hydrationUiNow,
          updatedAt: hydrationUiNow,
        ),
      );

      for (final theme in [AppTheme.light, AppTheme.dark]) {
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: theme,
              home: Scaffold(
                body: HydrationRepositoryScope(
                  entries: hydration.entryRepository,
                  goals: hydration.goalRepository,
                  child: ProgressPage(
                    key: ValueKey('progress_prompt5_${theme.brightness}'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await _jumpToProgressSection(tester, 'Long-term progress');
        final longTermIcon = tester.widget<Icon>(
          find.byIcon(Icons.insights_outlined).first,
        );
        expect(longTermIcon.color, theme.colorScheme.onPrimaryContainer);

        await _jumpToProgressSection(tester, 'Daily activity');
        final dailyActivityIcon = tester.widget<Icon>(
          find.byIcon(Icons.directions_walk_outlined).first,
        );
        expect(dailyActivityIcon.color, theme.colorScheme.onPrimaryContainer);

        final hydrationIcon = tester.widget<Icon>(
          find.byIcon(Icons.water_drop_outlined).first,
        );
        expect(hydrationIcon.color, theme.colorScheme.onPrimaryContainer);

        final belowGoalText = find.text('Below current goal');
        await tester.ensureVisible(belowGoalText);
        await tester.pumpAndSettle();
        final belowGoalWrap = find
            .ancestor(of: belowGoalText, matching: find.byType(Wrap))
            .first;
        final swatchPaint = tester.widget<CustomPaint>(
          find
              .descendant(of: belowGoalWrap, matching: find.byType(CustomPaint))
              .first,
        );
        final dynamic painter = swatchPaint.painter;
        expect(painter.color, AppColors.dataBlueOf(theme.brightness));
        expect(tester.takeException(), isNull);
      }
    },
  );

  final exercises = const LocalExerciseRepository();
  final exercise = exercises.getAllBuiltInExercises().first;

  testWidgets(
    'renders retained workout metrics and frequency chart without deprecated widgets',
    (tester) async {
      final fixedNow = DateTime(2026, 12, 2, 14);
      final repository = _Analytics([_record(exercise)]);
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            home: Scaffold(
              body: ProgressPage(
                clock: () => fixedNow,
                repository: repository,
                exercises: exercises,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Progress'), findsOneWidget);
      await _jumpToProgressSection(tester, 'Workouts');
      expect(find.text('Completed workouts'), findsOneWidget);
      expect(
        find.text('Completed workout records · 30 days selected'),
        findsOneWidget,
      );
      expect(find.text('Recorded duration'), findsNothing);
      expect(find.text('Active strength days'), findsOneWidget);
      expect(find.text('Average per week'), findsOneWidget);
      expect(find.textContaining('workouts/week'), findsOneWidget);
      expect(
        find.byKey(const Key('analytics_duration_semantics_note')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('analytics_duration_sources_toggle')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('analytics_strength_scope_note')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('analytics_duration_excluded_summary')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('analytics_duration_breakdown')),
        findsNothing,
      );
      expect(find.text('Workout frequency'), findsOneWidget);
      expect(find.byKey(const Key('workout_frequency_chart')), findsOneWidget);

      expect(find.text('Average recorded duration'), findsNothing);
      expect(find.text('Completed sets'), findsNothing);
      expect(find.text('Completed reps'), findsNothing);
      expect(find.text('Weighted volume'), findsNothing);
      expect(find.text('Sessions with duration'), findsNothing);
      expect(find.text('Training volume'), findsNothing);
      expect(find.text('Exercise frequency by category'), findsNothing);
      expect(find.text('Most frequently performed'), findsNothing);
      expect(
        find.text('Exercise performance & bests in this range'),
        findsNothing,
      );
      expect(find.text('Recent workouts'), findsNothing);
      expect(
        find.byKey(const Key('analytics_volume_semantics_note')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('analytics_exercise_selector')),
        findsNothing,
      );
      expect(find.textContaining('Estimated 1RM · Epley:'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('partial workout pages are labeled in Progress', (tester) async {
    final repository = _Analytics([_record(exercise)])..isPartial = true;
    await tester.pumpWidget(
      _reducedMotionApp(
        MaterialApp(
          home: Scaffold(
            body: ProgressPage(repository: repository, exercises: exercises),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _jumpToProgressSection(tester, 'Workouts');
    expect(find.byKey(const Key('progress_workout_partial')), findsOneWidget);
  });

  testWidgets('selected date ranges use consistent repository bounds', (
    tester,
  ) async {
    final repository = _Analytics([_record(exercise)]);
    await tester.pumpWidget(
      _reducedMotionApp(
        MaterialApp(
          home: Scaffold(
            body: ProgressPage(repository: repository, exercises: exercises),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(repository.from, isNotNull);
    expect(repository.through, isNotNull);
    expect(repository.through!.difference(repository.from!).inDays, 30);
    expect(find.byKey(const Key('analytics_range_ninetyDays')), findsNothing);
    expect(find.byKey(const Key('analytics_range_allHistory')), findsNothing);
    await _scrollProgressUntil(
      tester,
      find.byKey(const Key('analytics_range_sevenDays')),
    );
    await tester.tap(find.byKey(const Key('analytics_range_sevenDays')));
    await tester.pumpAndSettle();
    expect(repository.through!.difference(repository.from!).inDays, 7);
    await tester.tap(find.byKey(const Key('analytics_range_thirtyDays')));
    await tester.pumpAndSettle();
    expect(repository.through!.difference(repository.from!).inDays, 30);
  });

  testWidgets('empty and sanitized error states allow retry', (tester) async {
    tester.view.physicalSize = const Size(800, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repository = _Analytics(const [])..fail = true;
    await tester.pumpWidget(
      _reducedMotionApp(
        MaterialApp(
          home: Scaffold(
            body: ProgressPage(repository: repository, exercises: exercises),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _jumpToProgressSection(tester, 'Workouts');
    expect(find.textContaining('temporarily unavailable'), findsOneWidget);
    repository.fail = false;
    await _scrollProgressUntil(
      tester,
      find.byKey(const Key('retry_workout_analytics')),
    );
    await tester.tap(find.byKey(const Key('retry_workout_analytics')));
    await tester.pumpAndSettle();
    await _scrollProgressUntil(
      tester,
      find.text('No completed workouts in this range'),
    );
    expect(find.text('No completed workouts in this range'), findsOneWidget);
  });

  testWidgets('unexpected workout repository exception exits loading safely', (
    tester,
  ) async {
    final repository = _Analytics(const [])..throwOnAnalytics = true;
    await tester.pumpWidget(
      _reducedMotionApp(
        MaterialApp(
          home: Scaffold(
            body: ProgressPage(repository: repository, exercises: exercises),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('analytics_loading')), findsNothing);
    await _jumpToProgressSection(tester, 'Workouts');
    expect(find.textContaining('temporarily unavailable'), findsOneWidget);
    expect(find.byKey(const Key('retry_workout_analytics')), findsOneWidget);
  });

  testWidgets(
    'Progress category navigation scrolls to sections within the same list',
    (tester) async {
      tester.view.physicalSize = const Size(800, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            home: Scaffold(
              body: ProgressPage(
                repository: _Analytics(const []),
                exercises: exercises,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('progress_analytics_list')), findsOneWidget);
      final jumpButton = find.byKey(const Key('progress_jump_to_section'));
      expect(jumpButton, findsNothing);
      expect(find.text('Weekly progress'), findsOneWidget);

      await _revealProgressNavigation(tester);
      expect(jumpButton, findsOneWidget);
      expect(tester.getSize(jumpButton).height, greaterThanOrEqualTo(48));
      await tester.tap(jumpButton);
      await tester.pumpAndSettle();
      for (final key in const [
        'progress_jump_weekly_progress',
        'progress_jump_long-term_progress',
        'progress_jump_workouts',
        'progress_jump_nutrition',
        'progress_jump_cardio',
        'progress_jump_history',
        'progress_jump_goal_completion',
      ]) {
        expect(find.byKey(Key(key)), findsOneWidget);
      }
      expect(find.byKey(const Key('progress_jump_weight')), findsNothing);
      expect(
        find.byKey(const Key('progress_jump_daily_activity')),
        findsNothing,
      );
      expect(find.byKey(const Key('progress_jump_photos')), findsNothing);
      expect(find.text('Fitness goals & targets'), findsNothing);
      await tester.tap(find.byKey(const Key('progress_jump_workouts')));
      await tester.pumpAndSettle();

      final pinnedRect = tester.getRect(jumpButton);
      final workoutHeading = tester.getRect(find.text('Workout analysis'));
      expect(workoutHeading.top, greaterThanOrEqualTo(pinnedRect.bottom));
      expect(workoutHeading.top, lessThan(tester.view.physicalSize.height));

      await _jumpToProgressSection(tester, 'Long-term progress');
      final longTermRect = tester.getRect(
        find.byKey(const Key('long_term_progress_heading')),
      );
      expect(
        longTermRect.top,
        greaterThanOrEqualTo(tester.getRect(jumpButton).bottom),
      );
      expect(
        find.byKey(const Key('analytics_range_thirtyDays')),
        findsOneWidget,
      );

      await _jumpToProgressSection(tester, 'Goal completion');
      final goalSection = tester.getRect(
        find.byKey(const Key('progress_goal_completion')),
      );
      expect(
        goalSection.top,
        greaterThanOrEqualTo(tester.getRect(jumpButton).bottom),
      );
      expect(goalSection.top, lessThan(tester.view.physicalSize.height));
      expect(find.byKey(const Key('progress_analytics_list')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Progress heading exposes semantics, stays clean without intro prose, and reveals contextual navigation on upward scroll',
    (tester) async {
      tester.view.physicalSize = const Size(412, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final semanticsHandle = tester.ensureSemantics();
      try {
        final hydration = FakeHydrationRepository();
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              home: Scaffold(
                body: HydrationRepositoryScope(
                  entries: hydration.entryRepository,
                  goals: hydration.goalRepository,
                  child: ProgressPage(
                    repository: _Analytics(const []),
                    exercises: exercises,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final headingFinder = find.byKey(const Key('progress_page_heading'));
        expect(headingFinder, findsOneWidget);
        expect(
          tester
              .getSemantics(find.bySemanticsLabel('Progress'))
              .flagsCollection
              .isHeader,
          isTrue,
        );
        expect(
          find.textContaining('Review this week’s activity'),
          findsNothing,
        );

        final jumpButton = find.byKey(const Key('progress_jump_to_section'));
        final listFinder = find.byKey(const Key('progress_analytics_list'));
        expect(jumpButton, findsNothing);
        expect(find.text('Weekly progress'), findsOneWidget);

        // Scroll past the heading: downward scroll keeps navigation hidden.
        await tester.drag(listFinder, const Offset(0, -1400));
        await tester.pumpAndSettle();
        expect(headingFinder, findsNothing);
        expect(jumpButton, findsNothing);

        // Upward scroll reveals contextual navigation with active section label.
        await tester.drag(listFinder, const Offset(0, 120));
        await tester.pumpAndSettle();
        expect(jumpButton, findsOneWidget);
        final pinnedRect = tester.getRect(jumpButton);
        expect(pinnedRect.top, greaterThanOrEqualTo(0));
        expect(pinnedRect.top, lessThan(40));
        expect(
          find.descendant(
            of: jumpButton,
            matching: find.text('Weekly progress'),
          ),
          findsNothing,
        );

        // Conditional destination appears when hydration repository is present.
        await tester.tap(jumpButton);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('progress_jump_daily_activity')),
          findsOneWidget,
        );
        await tester.tap(jumpButton);
        await tester.pumpAndSettle();

        // Scroll back to the top and confirm navigation hides cleanly.
        await tester.drag(listFinder, const Offset(0, 4000));
        await tester.pumpAndSettle();
        expect(jumpButton, findsNothing);
        expect(headingFinder, findsOneWidget);
        expect(find.text('Weekly progress'), findsOneWidget);
        expect(
          find.descendant(of: listFinder, matching: find.byType(Scrollable)),
          findsWidgets,
        );
        expect(tester.takeException(), isNull);
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets('Progress navigation stays usable at 320 px and 200% text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      _reducedMotionApp(
        MaterialApp(
          home: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(2)),
              child: Scaffold(
                body: ProgressPage(
                  repository: _Analytics(const []),
                  exercises: exercises,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final jumpButton = find.byKey(const Key('progress_jump_to_section'));
    expect(jumpButton, findsNothing);
    await _revealProgressNavigation(tester);
    expect(jumpButton, findsOneWidget);
    expect(tester.getSize(jumpButton).height, greaterThanOrEqualTo(48));
    await tester.tap(jumpButton);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('progress_jump_long-term_progress')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'renders in light and dark themes and stays scrollable on a narrow screen',
    (tester) async {
      final repository = _Analytics([_record(exercise)]);
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      for (final theme in [
        ThemeData.light(useMaterial3: true),
        ThemeData.dark(useMaterial3: true),
      ]) {
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: theme,
              home: Scaffold(
                body: ProgressPage(
                  repository: repository,
                  exercises: exercises,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('progress_analytics_list')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        await tester.drag(
          find.byKey(const Key('progress_analytics_list')),
          const Offset(0, -300),
        );
        await tester.pumpAndSettle();
      }
    },
  );

  testWidgets('complete Progress page tolerates 320 px width and 1.5x text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repository = _Analytics([_record(exercise)]);
    for (final brightness in [Brightness.light, Brightness.dark]) {
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: ThemeData(
              useMaterial3: true,
              colorSchemeSeed: Colors.teal,
              brightness: brightness,
            ),
            home: Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(1.5)),
                child: Scaffold(
                  body: ProgressPage(
                    repository: repository,
                    exercises: exercises,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('progress_analytics_list')), findsOneWidget);
      await _scrollProgressUntil(
        tester,
        find.byKey(const Key('progress_nutrition_section')),
      );
      expect(
        find.byKey(const Key('progress_nutrition_section')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets(
    'shows cardio aggregates without mixing strength metrics and preserves missing versus zero',
    (tester) async {
      final cardio =
          FakeCardioActivityRepository(clock: () => DateTime.utc(2026, 12, 8))
            ..activities.addAll([
              _cardio(
                '123e4567-e89b-42d3-a456-426614174101',
                CardioActivityType.running,
                distance: 0,
                calories: 0,
              ),
              _cardio(
                '123e4567-e89b-42d3-a456-426614174102',
                CardioActivityType.running,
              ),
              _cardio(
                '123e4567-e89b-42d3-a456-426614174103',
                CardioActivityType.swimming,
                date: DateTime.utc(2026, 12, 6, 10),
                distance: 1.25,
                calories: 80,
              ),
            ]);
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            home: Scaffold(
              body: CardioRepositoryScope(
                repository: cardio,
                child: ProgressPage(
                  repository: _Analytics([_record(exercise)]),
                  exercises: exercises,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _scrollProgressUntil(
        tester,
        find.byKey(const Key('cardio_progress_heading')),
      );
      expect(find.text('Cardio progress'), findsOneWidget);
      expect(
        find.text(
          '30 days selected · recorded cardio sessions and optional metrics',
        ),
        findsOneWidget,
      );
      expect(find.text('Recorded activities'), findsOneWidget);
      expect(find.text('3'), findsWidgets);
      expect(find.textContaining('1 missing'), findsWidgets);
      expect(find.textContaining('1.25 km'), findsWidgets);
      expect(find.textContaining('80 kcal'), findsWidgets);
      expect(find.text('Recorded cardio sessions · sessions'), findsOneWidget);
      expect(find.byKey(const Key('cardio_duration_chart')), findsNothing);
      expect(find.byKey(const Key('cardio_distance_chart')), findsNothing);
      expect(find.text('Cardio duration trend'), findsNothing);
      expect(find.text('Cardio distance trend'), findsNothing);
      expect(find.text('Recorded duration · minutes'), findsNothing);
      expect(find.text('Recorded distance · km'), findsNothing);
      expect(cardio.listQueries.single.limit, 100);
      expect(find.byKey(const Key('cardio_summary_calories')), findsOneWidget);
      expect(find.text('Recorded calories'), findsOneWidget);
      expect(find.text('Manually recorded calories'), findsNothing);
      expect(find.byKey(const Key('cardio_type_breakdown')), findsNothing);
      expect(find.byKey(const Key('cardio_recent_card')), findsNothing);
      expect(
        find.byKey(const Key('cardio_history_reference_note')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('open_cardio_history_from_progress')),
        findsNothing,
      );
      expect(find.byKey(const Key('open_cardio_history_error')), findsNothing);
      expect(find.byKey(const Key('open_cardio_history_empty')), findsNothing);
      expect(
        find.byKey(
          const Key(
            'progress_recent_cardio_123e4567-e89b-42d3-a456-426614174101',
          ),
        ),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'cardio retry, empty state, range bounds, history, detail and theme render',
    (tester) async {
      final cardio = FakeCardioActivityRepository()
        ..analyticsFailure = CardioFailureKind.unavailable;
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: ThemeData.dark(useMaterial3: true),
            home: Scaffold(
              body: CardioRepositoryScope(
                repository: cardio,
                child: ProgressPage(
                  repository: _Analytics(const []),
                  exercises: exercises,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _scrollProgressUntil(
        tester,
        find.byKey(const Key('cardio_progress_error')),
      );
      expect(find.textContaining('temporarily unavailable'), findsOneWidget);
      expect(find.byKey(const Key('open_cardio_history_error')), findsNothing);
      expect(find.text('Cardio history'), findsNothing);
      await _scrollProgressUntil(
        tester,
        find.byKey(const Key('retry_cardio_progress')),
      );
      await tester.ensureVisible(
        find.byKey(const Key('retry_cardio_progress')),
      );
      await tester.pumpAndSettle();
      cardio.analyticsFailure = null;
      await tester.tap(find.byKey(const Key('retry_cardio_progress')));
      await tester.pumpAndSettle();
      expect(find.text('No cardio activities in this range.'), findsOneWidget);
      expect(find.byKey(const Key('open_cardio_history_empty')), findsNothing);
      expect(find.text('Cardio history'), findsNothing);
      await tester.drag(
        find.byKey(const Key('progress_analytics_list')),
        const Offset(0, 4000),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('analytics_range_sevenDays')));
      await tester.pumpAndSettle();
      expect(cardio.analyticsQueries.last.$1, isNotNull);
      expect(
        cardio.analyticsQueries.last.$2!
            .difference(cardio.analyticsQueries.last.$1!)
            .inDays,
        7,
      );
      expect(find.byKey(const Key('open_cardio_history_empty')), findsNothing);
      expect(find.text('Cardio history'), findsNothing);
    },
  );

  testWidgets('late cardio range response cannot replace the newer selection', (
    tester,
  ) async {
    final cardio = FakeCardioActivityRepository();
    final first = Completer<CardioResult<CardioAnalytics>>();
    final second = Completer<CardioResult<CardioAnalytics>>();
    cardio.analyticsResponses.addAll([first, second]);
    await tester.pumpWidget(
      _reducedMotionApp(
        MaterialApp(
          home: Scaffold(
            body: CardioRepositoryScope(
              repository: cardio,
              child: ProgressPage(
                repository: _Analytics(const []),
                exercises: exercises,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await _scrollProgressUntil(
      tester,
      find.byKey(const Key('analytics_range_sevenDays')),
      settle: false,
    );
    await tester.tap(find.byKey(const Key('analytics_range_sevenDays')));
    await tester.pump();
    second.complete(CardioSuccess(_summary(2)));
    await tester.pumpAndSettle();
    first.complete(CardioSuccess(_summary(1)));
    await tester.pumpAndSettle();
    await _scrollProgressUntil(tester, find.text('Recorded activities'));
    expect(find.text('2'), findsWidgets);
    expect(cardio.analyticsQueries, hasLength(2));
  });

  testWidgets(
    'cardio summary cards use responsive grid, AppTypography.metricMedium, and place missing-data note directly below cards',
    (tester) async {
      final recentDate = DateTime.now().toUtc().subtract(
        const Duration(days: 1),
      );
      final cardio = FakeCardioActivityRepository()
        ..activities.addAll([
          _cardio(
            '123e4567-e89b-42d3-a456-426614174201',
            CardioActivityType.running,
            date: recentDate,
            durationSeconds: 1800,
            distance: 1.25,
            calories: 80,
          ),
          _cardio(
            '123e4567-e89b-42d3-a456-426614174202',
            CardioActivityType.running,
            date: recentDate.subtract(const Duration(days: 1)),
            durationSeconds: 95,
          ),
        ]);

      // Normal phone width: 2x2 summary grid.
      tester.view.physicalSize = const Size(412, 840);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: CardioRepositoryScope(
                repository: cardio,
                child: ProgressPage(
                  repository: _Analytics(const []),
                  exercises: exercises,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _scrollProgressUntil(
        tester,
        find.byKey(const Key('cardio_summary_grid')),
      );
      await tester.ensureVisible(find.byKey(const Key('cardio_summary_grid')));
      await tester.pumpAndSettle();

      final activitiesCard = find.byKey(const Key('cardio_summary_activities'));
      final durationCard = find.byKey(const Key('cardio_summary_duration'));
      final distanceCard = find.byKey(const Key('cardio_summary_distance'));
      final caloriesCard = find.byKey(const Key('cardio_summary_calories'));

      final activitiesRect = tester.getRect(activitiesCard);
      final durationRect = tester.getRect(durationCard);
      final distanceRect = tester.getRect(distanceCard);
      final caloriesRect = tester.getRect(caloriesCard);

      expect(activitiesRect.top, equals(durationRect.top));
      expect(activitiesRect.right, lessThanOrEqualTo(durationRect.left));
      expect(distanceRect.top, equals(caloriesRect.top));
      expect(distanceRect.top, greaterThan(activitiesRect.bottom));
      expect(distanceRect.right, lessThanOrEqualTo(caloriesRect.left));

      expect(
        find.descendant(
          of: caloriesCard,
          matching: find.text('Recorded calories'),
        ),
        findsOneWidget,
      );
      expect(find.text('Manually recorded calories'), findsNothing);
      expect(
        find.descendant(of: durationCard, matching: find.text('31m 35s')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: distanceCard,
          matching: find.text('1.25 km · 1 missing'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: caloriesCard,
          matching: find.text('80 kcal · 1 missing'),
        ),
        findsOneWidget,
      );

      final durationValueText = tester.widget<Text>(
        find.descendant(of: durationCard, matching: find.text('31m 35s')),
      );
      expect(
        durationValueText.style,
        AppTypography.metricCompact(Brightness.light).copyWith(
          color: Theme.of(
            tester.element(find.byKey(const Key('cardio_summary_grid'))),
          ).colorScheme.onSurface,
        ),
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('cardio_summary_grid')),
          matching: find.byType(AppCard),
        ),
        findsNothing,
      );

      final missingNote = find.byKey(const Key('cardio_missing_data_note'));
      expect(missingNote, findsOneWidget);
      expect(
        find.text(
          'Missing distance or calorie entries are excluded from totals.',
        ),
        findsOneWidget,
      );
      final gridRect = tester.getRect(
        find.byKey(const Key('cardio_summary_grid')),
      );
      final noteRect = tester.getRect(missingNote);
      expect(find.byKey(const Key('cardio_type_breakdown')), findsNothing);
      final activityTrendRect = tester.getRect(
        find.text('Cardio activity trend'),
      );
      expect(gridRect.top, greaterThanOrEqualTo(activityTrendRect.bottom));
      expect(noteRect.top, greaterThanOrEqualTo(gridRect.bottom));

      // Tablet/wide width: 4 cards across in a single row.
      tester.view.physicalSize = const Size(900, 900);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('cardio_summary_grid')));
      await tester.pumpAndSettle();
      final wideActivities = tester.getRect(activitiesCard);
      final wideDuration = tester.getRect(durationCard);
      final wideDistance = tester.getRect(distanceCard);
      final wideCalories = tester.getRect(caloriesCard);
      expect(wideActivities.top, equals(wideDuration.top));
      expect(wideDuration.top, equals(wideDistance.top));
      expect(wideDistance.top, equals(wideCalories.top));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'cardio summary cards adapt safely at 320 px and enlarged text scale in dark theme',
    (tester) async {
      final recentDate = DateTime.now().toUtc().subtract(
        const Duration(days: 1),
      );
      final cardio = FakeCardioActivityRepository()
        ..activities.add(
          _cardio(
            '123e4567-e89b-42d3-a456-426614174203',
            CardioActivityType.jumpRope,
            date: recentDate,
            durationSeconds: 45,
          ),
        );

      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.dark,
            home: Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(1.5)),
                child: Scaffold(
                  body: CardioRepositoryScope(
                    repository: cardio,
                    child: ProgressPage(
                      repository: _Analytics(const []),
                      exercises: exercises,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _scrollProgressUntil(
        tester,
        find.byKey(const Key('cardio_summary_grid')),
      );
      await tester.ensureVisible(find.byKey(const Key('cardio_summary_grid')));
      await tester.pumpAndSettle();

      final activitiesRect = tester.getRect(
        find.byKey(const Key('cardio_summary_activities')),
      );
      final durationRect = tester.getRect(
        find.byKey(const Key('cardio_summary_duration')),
      );
      final distanceRect = tester.getRect(
        find.byKey(const Key('cardio_summary_distance')),
      );
      final caloriesRect = tester.getRect(
        find.byKey(const Key('cardio_summary_calories')),
      );

      // Single-column fallback at 320 px and 1.5x text scale.
      expect(activitiesRect.bottom, lessThanOrEqualTo(durationRect.top));
      expect(durationRect.bottom, lessThanOrEqualTo(distanceRect.top));
      expect(distanceRect.bottom, lessThanOrEqualTo(caloriesRect.top));

      final durationValue = tester.widget<Text>(
        find.descendant(
          of: find.byKey(const Key('cardio_summary_duration')),
          matching: find.text('45s'),
        ),
      );
      expect(
        durationValue.style,
        AppTypography.metricCompact(Brightness.dark).copyWith(
          color: Theme.of(
            tester.element(find.byKey(const Key('cardio_summary_grid'))),
          ).colorScheme.onSurface,
        ),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'cardio summary cards format sub-minute, sub-hour, hour+ durations, Not recorded, zero values, and hide note when complete',
    (tester) async {
      final recentDate = DateTime.now().toUtc().subtract(
        const Duration(days: 1),
      );
      final cardio = FakeCardioActivityRepository()
        ..activities.add(
          _cardio(
            '123e4567-e89b-42d3-a456-426614174204',
            CardioActivityType.running,
            date: recentDate,
            durationSeconds: 45,
          ),
        );

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            home: Scaffold(
              body: CardioRepositoryScope(
                repository: cardio,
                child: ProgressPage(
                  repository: _Analytics(const []),
                  exercises: exercises,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _scrollProgressUntil(
        tester,
        find.byKey(const Key('cardio_summary_grid')),
      );

      expect(
        find.descendant(
          of: find.byKey(const Key('cardio_summary_duration')),
          matching: find.text('45s'),
        ),
        findsOneWidget,
      );
      expect(find.text('0h 0m'), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const Key('cardio_summary_distance')),
          matching: find.text('Not recorded'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('cardio_summary_calories')),
          matching: find.text('Not recorded'),
        ),
        findsOneWidget,
      );
      expect(find.text('Unavailable'), findsNothing);
      expect(find.byKey(const Key('cardio_missing_data_note')), findsOneWidget);

      // Explicit zeroes and sub-hour duration (< 1 hour omits leading 0h) hide missing note when complete.
      cardio.activities
        ..clear()
        ..add(
          _cardio(
            '123e4567-e89b-42d3-a456-426614174205',
            CardioActivityType.stationaryCycling,
            date: recentDate,
            durationSeconds: 1800,
            distance: 0,
            calories: 0,
          ),
        );
      await tester.drag(
        find.byKey(const Key('progress_analytics_list')),
        const Offset(0, 6000),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const Key('analytics_range_sevenDays')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('analytics_range_sevenDays')));
      await tester.pumpAndSettle();
      await _scrollProgressUntil(
        tester,
        find.byKey(const Key('cardio_summary_grid')),
      );

      expect(
        find.descendant(
          of: find.byKey(const Key('cardio_summary_duration')),
          matching: find.text('30m'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('cardio_summary_distance')),
          matching: find.text('0 km'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('cardio_summary_calories')),
          matching: find.text('0 kcal'),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('cardio_missing_data_note')), findsNothing);

      // Duration >= 1 hour displays hours and minutes clearly.
      cardio.activities
        ..clear()
        ..add(
          _cardio(
            '123e4567-e89b-42d3-a456-426614174206',
            CardioActivityType.hiking,
            date: recentDate,
            durationSeconds: 5400,
            distance: 6.5,
            calories: 420,
          ),
        );
      await tester.drag(
        find.byKey(const Key('progress_analytics_list')),
        const Offset(0, 6000),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const Key('analytics_range_thirtyDays')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('analytics_range_thirtyDays')));
      await tester.pumpAndSettle();
      await _scrollProgressUntil(
        tester,
        find.byKey(const Key('cardio_summary_grid')),
      );

      expect(
        find.descendant(
          of: find.byKey(const Key('cardio_summary_duration')),
          matching: find.text('1h 30m'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('cardio_summary_distance')),
          matching: find.text('6.50 km'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('cardio_summary_calories')),
          matching: find.text('420 kcal'),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('cardio_missing_data_note')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'cardio progress preserves summary metrics, trend charts, and spacing while omitting removed cards and history entry points',
    (tester) async {
      final now = DateTime.now().toUtc();
      final dayOne = now.subtract(const Duration(days: 1));
      final dayTwo = now.subtract(const Duration(days: 2));
      final dayThree = now.subtract(const Duration(days: 3));
      final dayFour = now.subtract(const Duration(days: 4));

      final cardio = FakeCardioActivityRepository()
        ..activities.addAll([
          _cardio(
            '123e4567-e89b-42d3-a456-426614174401',
            CardioActivityType.running,
            date: dayOne,
            durationSeconds: 45,
            distance: 1.2,
            calories: 80,
          ),
          _cardio(
            '123e4567-e89b-42d3-a456-426614174402',
            CardioActivityType.swimming,
            date: dayTwo,
            durationSeconds: 1800,
            distance: 1.25,
          ),
          _cardio(
            '123e4567-e89b-42d3-a456-426614174403',
            CardioActivityType.outdoorCycling,
            date: dayThree,
            durationSeconds: 2400,
            distance: 0,
            calories: 0,
          ),
          _cardio(
            '123e4567-e89b-42d3-a456-426614174404',
            CardioActivityType.hiking,
            date: dayFour,
            durationSeconds: 3600,
          ),
        ]);

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: CardioRepositoryScope(
                repository: cardio,
                child: ProgressPage(
                  repository: _Analytics(const []),
                  exercises: exercises,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final activityChart = find.byKey(const Key('cardio_activity_chart'));
      await _scrollProgressUntil(tester, activityChart);
      await tester.ensureVisible(activityChart);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('cardio_summary_grid')), findsOneWidget);
      expect(find.byKey(const Key('cardio_summary_calories')), findsOneWidget);
      expect(find.text('Recorded calories'), findsOneWidget);
      expect(find.text('Manually recorded calories'), findsNothing);
      expect(activityChart, findsOneWidget);
      expect(find.byKey(const Key('cardio_duration_chart')), findsNothing);
      expect(find.byKey(const Key('cardio_distance_chart')), findsNothing);
      expect(find.text('Cardio duration trend'), findsNothing);
      expect(find.text('Cardio distance trend'), findsNothing);

      expect(find.byKey(const Key('cardio_type_breakdown')), findsNothing);
      expect(find.byKey(const Key('cardio_recent_card')), findsNothing);
      expect(
        find.byKey(const Key('open_cardio_history_from_progress')),
        findsNothing,
      );
      expect(find.byKey(const Key('open_cardio_history_error')), findsNothing);
      expect(find.byKey(const Key('open_cardio_history_empty')), findsNothing);
      expect(find.text('Cardio history'), findsNothing);
      expect(
        find.byKey(const Key('cardio_history_reference_note')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('cardio_recent_partial_empty')),
        findsNothing,
      );
      expect(
        find.byKey(
          const Key(
            'progress_recent_cardio_123e4567-e89b-42d3-a456-426614174401',
          ),
        ),
        findsNothing,
      );

      // Activity history section remains present below Cardio progress.
      final activityHistory = find.byKey(
        const Key('progress_activity_history_section'),
      );
      await _scrollProgressUntil(tester, activityHistory);
      expect(activityHistory, findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'cardio distinguishes genuine empty state from partial-history failure when recent list fails',
    (tester) async {
      final recentDate = DateTime.now().toUtc().subtract(
        const Duration(days: 1),
      );
      final cardio = FakeCardioActivityRepository()
        ..activities.add(
          _cardio(
            '123e4567-e89b-42d3-a456-426614174405',
            CardioActivityType.rowing,
            date: recentDate,
            durationSeconds: 900,
          ),
        )
        ..listFailure = CardioFailureKind.unavailable;

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: CardioRepositoryScope(
                repository: cardio,
                child: ProgressPage(
                  repository: _Analytics(const []),
                  exercises: exercises,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await _scrollProgressUntil(
        tester,
        find.byKey(const Key('progress_cardio_trend_partial')),
      );
      await tester.ensureVisible(
        find.byKey(const Key('progress_cardio_trend_partial')),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('cardio_summary_grid')), findsOneWidget);
      expect(
        find.byKey(const Key('progress_cardio_trend_partial')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('cardio_recent_card')), findsNothing);
      expect(
        find.byKey(const Key('cardio_recent_partial_empty')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('open_cardio_history_from_progress')),
        findsNothing,
      );
      expect(find.text('No recent activities in this range.'), findsNothing);
      expect(find.byKey(const Key('cardio_progress_empty')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'cardio progress adapts cleanly at 320 px and 1.5x text scale without overflow',
    (tester) async {
      final recentDate = DateTime.now().toUtc().subtract(
        const Duration(days: 1),
      );
      final cardio = FakeCardioActivityRepository()
        ..activities.addAll([
          _cardio(
            '123e4567-e89b-42d3-a456-426614174406',
            CardioActivityType.stairClimbing,
            date: recentDate,
            durationSeconds: 1850,
            distance: 2.5,
            calories: 310,
          ),
          _cardio(
            '123e4567-e89b-42d3-a456-426614174407',
            CardioActivityType.elliptical,
            date: recentDate.subtract(const Duration(days: 1)),
            durationSeconds: 45,
          ),
        ]);

      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.dark,
            home: Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(1.5)),
                child: Scaffold(
                  body: CardioRepositoryScope(
                    repository: cardio,
                    child: ProgressPage(
                      repository: _Analytics(const []),
                      exercises: exercises,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await _scrollProgressUntil(
        tester,
        find.byKey(const Key('cardio_summary_grid')),
      );
      await tester.ensureVisible(find.byKey(const Key('cardio_summary_grid')));
      await tester.pumpAndSettle();

      expect(find.text('Recorded calories'), findsOneWidget);
      expect(find.text('Manually recorded calories'), findsNothing);
      expect(find.byKey(const Key('cardio_type_breakdown')), findsNothing);
      expect(find.byKey(const Key('cardio_recent_card')), findsNothing);
      expect(
        find.byKey(const Key('open_cardio_history_from_progress')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('cardio_history_reference_note')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Progress week navigation loads previous calendar week', (
    tester,
  ) async {
    final repository = HomeDashboardRepository(currentUserId: () => owner);
    await tester.pumpWidget(
      _reducedMotionApp(
        MaterialApp(
          home: Scaffold(
            body: ProgressPage(
              repository: _Analytics(const []),
              exercises: exercises,
              weeklyRepository: repository,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final now = DateTime.now();
    final current = WeeklyProgressAnalytics.bounds(now);
    final localizations = MaterialLocalizations.of(
      tester.element(find.byType(ProgressPage)),
    );
    String label(DateTime from, DateTime through) =>
        '${localizations.formatMediumDate(DateTime(from.year, from.month, from.day))} – '
        '${localizations.formatMediumDate(DateTime(through.year, through.month, through.day))}';
    expect(find.text(label(current.from, current.through)), findsOneWidget);
    await tester.tap(find.byTooltip('Previous week'));
    await tester.pumpAndSettle();
    final previous = WeeklyProgressAnalytics.bounds(
      now.subtract(const Duration(days: 7)),
    );
    expect(find.text(label(previous.from, previous.through)), findsOneWidget);
    await tester.tap(find.byTooltip('Next week'));
    await tester.pumpAndSettle();
    expect(find.text(label(current.from, current.through)), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    repository.dispose();
  });

  testWidgets(
    'same-user auth emission during in-flight weekly load does not surface unavailable error',
    (tester) async {
      final gate = Completer<void>();
      final changes = StreamController<String?>.broadcast();
      final steps = FakeDailyStepsRepository()..listGatesByCall[1] = gate;
      final today = DateTime.now();
      final todayUtc = DateTime.utc(today.year, today.month, today.day);
      steps.records['today'] = DailyStepRecord(
        id: '123e4567-e89b-42d3-a456-426614174991',
        ownerUserId: owner,
        calendarDate: todayUtc,
        stepCount: 4200,
        source: StepRecordingSource.manual,
        createdAt: todayUtc,
        updatedAt: todayUtc,
      );
      final weeklyRepo = HomeDashboardRepository(
        currentUserId: () => owner,
        authenticatedUserChanges: changes.stream,
        steps: steps,
      );

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            home: Scaffold(
              body: ProgressPage(
                repository: _Analytics(const []),
                exercises: exercises,
                weeklyRepository: weeklyRepo,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(const Key('weekly_progress_loading')), findsOneWidget);

      changes.add(owner);
      changes.add(owner.toUpperCase());
      await tester.pump();
      gate.complete();
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Weekly history is temporarily unavailable. Retry to load it again.',
        ),
        findsNothing,
      );
      expect(
        find.text('Weekly history is unavailable. Retry to load it again.'),
        findsNothing,
      );
      expect(find.byKey(const Key('weekly_progress_loading')), findsNothing);
      expect(find.text('4,200 steps'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      weeklyRepo.dispose();
      await changes.close();
    },
  );

  testWidgets(
    'superseded weekly request recovers once when owner is unchanged and stops cleanly if superseded again',
    (tester) async {
      // Single supersede recovers cleanly via one bounded retry.
      final firstGate = Completer<void>();
      final secondGate = Completer<void>();
      final steps = FakeDailyStepsRepository()
        ..listGatesByCall[1] = firstGate
        ..listGatesByCall[2] = secondGate;
      final today = DateTime.now();
      final todayUtc = DateTime.utc(today.year, today.month, today.day);
      steps.records['today'] = DailyStepRecord(
        id: '123e4567-e89b-42d3-a456-426614174992',
        ownerUserId: owner,
        calendarDate: todayUtc,
        stepCount: 5300,
        source: StepRecordingSource.manual,
        createdAt: todayUtc,
        updatedAt: todayUtc,
      );
      final weeklyRepo = HomeDashboardRepository(
        currentUserId: () => owner,
        steps: steps,
      );

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            home: Scaffold(
              body: ProgressPage(
                repository: _Analytics(const []),
                exercises: exercises,
                weeklyRepository: weeklyRepo,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(steps.listCalls, 1);

      weeklyRepo.invalidate();
      firstGate.complete();
      await tester.pump();
      await tester.pump();
      expect(steps.listCalls, 2);

      secondGate.complete();
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Weekly history is temporarily unavailable. Retry to load it again.',
        ),
        findsNothing,
      );
      expect(find.text('5,300 steps'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      weeklyRepo.dispose();

      // Double supersede stops loading cleanly without infinite retries or false error.
      final doubleFirst = Completer<void>();
      final doubleSecond = Completer<void>();
      final doubleSteps = FakeDailyStepsRepository()
        ..listGatesByCall[1] = doubleFirst
        ..listGatesByCall[2] = doubleSecond;
      final doubleRepo = HomeDashboardRepository(
        currentUserId: () => owner,
        steps: doubleSteps,
      );

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            home: Scaffold(
              body: ProgressPage(
                repository: _Analytics(const []),
                exercises: exercises,
                weeklyRepository: doubleRepo,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      doubleRepo.invalidate();
      doubleFirst.complete();
      await tester.pump();
      await tester.pump();
      expect(doubleSteps.listCalls, 2);

      doubleRepo.invalidate();
      doubleSecond.complete();
      await tester.pumpAndSettle();

      expect(doubleSteps.listCalls, 2);
      expect(find.byKey(const Key('weekly_progress_loading')), findsNothing);
      expect(
        find.text(
          'Weekly history is temporarily unavailable. Retry to load it again.',
        ),
        findsNothing,
      );
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      doubleRepo.dispose();
    },
  );

  testWidgets(
    'unauthenticated weekly failure shows distinct message and Retry recovers when signed in',
    (tester) async {
      String? currentOwner;
      final weeklyRepo = HomeDashboardRepository(
        currentUserId: () => currentOwner,
      );

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            home: Scaffold(
              body: ProgressPage(
                repository: _Analytics(const []),
                exercises: exercises,
                weeklyRepository: weeklyRepo,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Sign in to view weekly progress.'), findsOneWidget);
      expect(
        find.text(
          'Weekly history is temporarily unavailable. Retry to load it again.',
        ),
        findsNothing,
      );

      currentOwner = owner;
      final weeklyRetry = find.descendant(
        of: find.byKey(const Key('progress_weekly_overview')),
        matching: find.text('Retry'),
      );
      await tester.tap(weeklyRetry);
      await tester.pumpAndSettle();

      expect(find.text('Sign in to view weekly progress.'), findsNothing);
      expect(find.byKey(const Key('weekly_snapshot_grid')), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      weeklyRepo.dispose();
    },
  );

  testWidgets(
    'account owner change during in-flight weekly load clears data and reports owner change',
    (tester) async {
      String? currentOwner = owner;
      const otherOwner = '123e4567-e89b-42d3-a456-426614174999';
      final gate = Completer<void>();
      final today = DateTime.now();
      final todayUtc = DateTime.utc(today.year, today.month, today.day);
      final steps = FakeDailyStepsRepository()..listGatesByCall[1] = gate;
      steps.records['old_owner'] = DailyStepRecord(
        id: '123e4567-e89b-42d3-a456-426614174995',
        ownerUserId: owner,
        calendarDate: todayUtc,
        stepCount: 9876,
        source: StepRecordingSource.manual,
        createdAt: todayUtc,
        updatedAt: todayUtc,
      );
      // No authenticatedUserChanges stream here, so currentUserId() changes
      // mid-flight before any listener resets _weeklyRequest.
      final weeklyRepo = HomeDashboardRepository(
        currentUserId: () => currentOwner,
        steps: steps,
      );

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            home: Scaffold(
              body: ProgressPage(
                repository: _Analytics(const []),
                exercises: exercises,
                weeklyRepository: weeklyRepo,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(const Key('weekly_progress_loading')), findsOneWidget);

      currentOwner = otherOwner;
      gate.complete();
      await tester.pumpAndSettle();

      expect(
        find.text('Your account changed while weekly history was loading.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('weekly_snapshot_grid')), findsNothing);
      expect(find.text('9,876 steps'), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      weeklyRepo.dispose();
    },
  );

  testWidgets(
    'auth stream owner change during in-flight weekly load discards old-owner data and reloads for new owner',
    (tester) async {
      String? currentOwner = owner;
      const otherOwner = '123e4567-e89b-42d3-a456-426614174999';
      final gate = Completer<void>();
      final changes = StreamController<String?>.broadcast();
      final today = DateTime.now();
      final todayUtc = DateTime.utc(today.year, today.month, today.day);
      final oldOwnerRecord = DailyStepRecord(
        id: '123e4567-e89b-42d3-a456-426614174996',
        ownerUserId: owner,
        calendarDate: todayUtc,
        stepCount: 9876,
        source: StepRecordingSource.manual,
        createdAt: todayUtc,
        updatedAt: todayUtc,
      );
      final newOwnerRecord = DailyStepRecord(
        id: '123e4567-e89b-42d3-a456-426614174997',
        ownerUserId: otherOwner,
        calendarDate: todayUtc,
        stepCount: 1234,
        source: StepRecordingSource.manual,
        createdAt: todayUtc,
        updatedAt: todayUtc,
      );
      final steps = FakeDailyStepsRepository()..listGatesByCall[1] = gate;
      steps.listPageOverride = (call, _) {
        // Call 1 runs for old owner (current week); subsequent calls run for
        // otherOwner after the auth stream emits (current week + previous week).
        if (call == 1) return [oldOwnerRecord];
        final isCurrentWeekCall = call == 2;
        return isCurrentWeekCall ? [newOwnerRecord] : const [];
      };
      final weeklyRepo = HomeDashboardRepository(
        currentUserId: () => currentOwner,
        authenticatedUserChanges: changes.stream,
        steps: steps,
      );

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            home: Scaffold(
              body: ProgressPage(
                repository: _Analytics(const []),
                exercises: exercises,
                weeklyRepository: weeklyRepo,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(const Key('weekly_progress_loading')), findsOneWidget);

      currentOwner = otherOwner;
      changes.add(otherOwner);
      gate.complete();
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('weekly_progress_loading')), findsNothing);
      expect(find.text('9,876 steps'), findsNothing);
      expect(find.text('1,234 steps'), findsOneWidget);
      expect(
        find.text(
          'Weekly history is temporarily unavailable. Retry to load it again.',
        ),
        findsNothing,
      );
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      weeklyRepo.dispose();
      await changes.close();
    },
  );

  testWidgets(
    'stale overlapping week response cannot overwrite the currently selected week',
    (tester) async {
      final stalePreviousGate = Completer<void>();
      final steps = FakeDailyStepsRepository()
        ..listGatesByCall[3] = stalePreviousGate;
      final today = DateTime.now();
      final currentBounds = WeeklyProgressAnalytics.bounds(today);
      final twoWeeksAgo = currentBounds.from.subtract(const Duration(days: 14));
      steps.records['current'] = DailyStepRecord(
        id: '123e4567-e89b-42d3-a456-426614174993',
        ownerUserId: owner,
        calendarDate: currentBounds.from,
        stepCount: 3100,
        source: StepRecordingSource.manual,
        createdAt: currentBounds.from,
        updatedAt: currentBounds.from,
      );
      steps.records['older'] = DailyStepRecord(
        id: '123e4567-e89b-42d3-a456-426614174994',
        ownerUserId: owner,
        calendarDate: twoWeeksAgo,
        stepCount: 77777,
        source: StepRecordingSource.manual,
        createdAt: twoWeeksAgo,
        updatedAt: twoWeeksAgo,
      );
      final weeklyRepo = HomeDashboardRepository(
        currentUserId: () => owner,
        steps: steps,
      );

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            home: Scaffold(
              body: ProgressPage(
                repository: _Analytics(const []),
                exercises: exercises,
                weeklyRepository: weeklyRepo,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(steps.listCalls, 2);
      expect(find.text('3,100 steps'), findsOneWidget);

      // Move to previous week (cached) which kicks off call 3 for week -2.
      await tester.tap(find.byTooltip('Previous week'));
      await tester.pump();
      expect(steps.listCalls, 3);

      // Immediately return to current week (cached) while call 3 is still pending.
      await tester.tap(find.byTooltip('Next week'));
      await tester.pumpAndSettle();

      // Complete the stale call 3; it must not replace the current week summary.
      stalePreviousGate.complete();
      await tester.pumpAndSettle();

      final localizations = MaterialLocalizations.of(
        tester.element(find.byType(ProgressPage)),
      );
      final currentLabel =
          '${localizations.formatMediumDate(DateTime(currentBounds.from.year, currentBounds.from.month, currentBounds.from.day))} – '
          '${localizations.formatMediumDate(DateTime(currentBounds.through.year, currentBounds.through.month, currentBounds.through.day))}';
      expect(find.text(currentLabel), findsOneWidget);
      expect(find.text('3,100 steps'), findsOneWidget);
      expect(find.text('77,777 steps'), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      weeklyRepo.dispose();
    },
  );

  testWidgets(
    'Long-term progress chapter transition, heading semantics, and range selector integrate cleanly',
    (tester) async {
      tester.view.physicalSize = const Size(412, 840);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final semanticsHandle = tester.ensureSemantics();
      try {
        final repository = _Analytics([_record(exercise)]);
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              home: Scaffold(
                body: ProgressPage(
                  repository: repository,
                  exercises: exercises,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await _jumpToProgressSection(tester, 'Long-term progress');
        final jumpButton = find.byKey(const Key('progress_jump_to_section'));
        final pinnedRect = tester.getRect(jumpButton);
        final longTermHeading = find.byKey(
          const Key('long_term_progress_heading'),
        );
        expect(longTermHeading, findsOneWidget);
        final headingRect = tester.getRect(longTermHeading);
        expect(headingRect.top, greaterThanOrEqualTo(pinnedRect.bottom));
        final iconRect = tester.getRect(
          find.descendant(
            of: longTermHeading,
            matching: find.byIcon(Icons.insights_outlined),
          ),
        );
        final titleRect = tester.getRect(
          find.descendant(
            of: longTermHeading,
            matching: find.text('Long-term progress'),
          ),
        );
        expect(
          (iconRect.center.dy - titleRect.center.dy).abs(),
          lessThanOrEqualTo(1.0),
        );
        expect(
          tester
              .getSemantics(find.bySemanticsLabel('Long-term progress'))
              .flagsCollection
              .isHeader,
          isTrue,
        );
        expect(
          find.text(
            'Explore your fitness trends across different time ranges.',
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('progress_long_term_divider')),
          findsOneWidget,
        );
        final selectorFinder = find.byKey(
          const Key('progress_long_term_range_selector'),
        );
        expect(selectorFinder, findsOneWidget);
        expect(tester.widget(selectorFinder), isA<Column>());
        expect(
          find.text('Historical range · recorded dates only'),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: jumpButton,
            matching: find.text('Long-term progress'),
          ),
          findsOneWidget,
        );

        // Verify only 7-day and 30-day range chips are rendered, meet 48 px minimum
        // height, default to 30 days, preserve active section, and ignore no-op re-taps.
        expect(
          find.descendant(
            of: selectorFinder,
            matching: find.byType(ChoiceChip),
          ),
          findsNWidgets(2),
        );
        expect(
          find.byKey(const Key('analytics_range_ninetyDays')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('analytics_range_allHistory')),
          findsNothing,
        );
        expect(
          find.descendant(of: selectorFinder, matching: find.text('90 days')),
          findsNothing,
        );
        expect(
          find.descendant(
            of: selectorFinder,
            matching: find.text('All history'),
          ),
          findsNothing,
        );
        expect(
          find.descendant(of: selectorFinder, matching: find.text('7 days')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: selectorFinder, matching: find.text('30 days')),
          findsOneWidget,
        );
        expect(
          tester
              .widget<ChoiceChip>(
                find.byKey(const Key('analytics_range_thirtyDays')),
              )
              .selected,
          isTrue,
        );
        for (final rangeKey in const [
          'analytics_range_sevenDays',
          'analytics_range_thirtyDays',
        ]) {
          final chip = find.byKey(Key(rangeKey));
          await Scrollable.ensureVisible(tester.element(chip), alignment: 0.5);
          await tester.pumpAndSettle();
          expect(tester.getSize(chip).height, greaterThanOrEqualTo(48));
        }

        final callsBeforeNoOp = repository.calls;
        await tester.ensureVisible(
          find.byKey(const Key('analytics_range_thirtyDays')),
        );
        await Scrollable.ensureVisible(
          tester.element(find.byKey(const Key('analytics_range_thirtyDays'))),
          alignment: 0.5,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('analytics_range_thirtyDays')));
        await tester.pumpAndSettle();
        expect(repository.calls, callsBeforeNoOp);

        await Scrollable.ensureVisible(
          tester.element(find.byKey(const Key('analytics_range_sevenDays'))),
          alignment: 0.5,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('analytics_range_sevenDays')));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<ChoiceChip>(
                find.byKey(const Key('analytics_range_sevenDays')),
              )
              .selected,
          isTrue,
        );
        await _jumpToProgressSection(tester, 'Long-term progress');
        expect(
          find.descendant(
            of: jumpButton,
            matching: find.text('Long-term progress'),
          ),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const Key('analytics_range_thirtyDays')));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<ChoiceChip>(
                find.byKey(const Key('analytics_range_thirtyDays')),
              )
              .selected,
          isTrue,
        );
        expect(
          find.descendant(
            of: jumpButton,
            matching: find.text('Long-term progress'),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    'Long-term range selector and pinned navigation tolerate 320 px and 200% text in light and dark themes',
    (tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      for (final brightness in [Brightness.light, Brightness.dark]) {
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: ThemeData(
                useMaterial3: true,
                colorSchemeSeed: Colors.teal,
                brightness: brightness,
              ),
              home: Builder(
                builder: (context) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: const TextScaler.linear(2)),
                  child: Scaffold(
                    body: ProgressPage(
                      key: ValueKey(brightness),
                      repository: _Analytics(const []),
                      exercises: exercises,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await _jumpToProgressSection(tester, 'Long-term progress');
        final longTermHeading = find.byKey(
          const Key('long_term_progress_heading'),
        );
        final iconRect = tester.getRect(
          find.descendant(
            of: longTermHeading,
            matching: find.byIcon(Icons.insights_outlined),
          ),
        );
        final titleRect = tester.getRect(
          find.descendant(
            of: longTermHeading,
            matching: find.text('Long-term progress'),
          ),
        );
        expect(
          (iconRect.center.dy - titleRect.center.dy).abs(),
          lessThanOrEqualTo(1.0),
        );
        final selectorFinder = find.byKey(
          const Key('progress_long_term_range_selector'),
        );
        expect(selectorFinder, findsOneWidget);
        expect(tester.widget(selectorFinder), isA<Column>());
        expect(
          find.byKey(const Key('analytics_range_sevenDays')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('analytics_range_thirtyDays')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('analytics_range_ninetyDays')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('analytics_range_allHistory')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'Hydration and Daily steps align responsively at 320 px with 1.5x/2x text across light and dark themes',
    (tester) async {
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final semanticsHandle = tester.ensureSemantics();
      try {
        final now = DateTime.now();
        final today = DateTime.utc(now.year, now.month, now.day);
        final todayKey = today.toIso8601String();
        final yesterday = today.subtract(const Duration(days: 1));
        final stepsRepo = FakeDailyStepsRepository()
          ..records[formatStepsDate(today)] = DailyStepRecord(
            id: '123e4567-e89b-42d3-a456-426614174100',
            ownerUserId: fakeStepsOwner,
            calendarDate: today,
            stepCount: 8400,
            source: StepRecordingSource.manual,
            createdAt: hydrationUiNow,
            updatedAt: hydrationUiNow,
          );
        final hydration = FakeHydrationRepository()
          ..goal = HydrationGoal(
            userId: hydrationUiOwner,
            targetMl: 2000,
            createdAt: hydrationUiNow,
            updatedAt: hydrationUiNow,
          )
          ..records.addAll([
            HydrationEntry(
              id: '123e4567-e89b-42d3-a456-426614174101',
              userId: hydrationUiOwner,
              amountMl: 1250,
              consumedDate: today,
              consumedAt: hydrationUiNow,
              createdAt: hydrationUiNow,
              updatedAt: hydrationUiNow,
            ),
            HydrationEntry(
              id: '123e4567-e89b-42d3-a456-426614174102',
              userId: hydrationUiOwner,
              amountMl: 2100,
              consumedDate: yesterday,
              consumedAt: hydrationUiNow,
              createdAt: hydrationUiNow,
              updatedAt: hydrationUiNow,
            ),
          ]);

        for (final (theme, scale) in [
          (AppTheme.light, 1.5),
          (AppTheme.dark, 2.0),
        ]) {
          await tester.pumpWidget(
            _reducedMotionApp(
              MaterialApp(
                theme: theme,
                home: Builder(
                  builder: (context) => MediaQuery(
                    data: MediaQuery.of(context)
                        .copyWith(textScaler: TextScaler.linear(scale)),
                    child: Scaffold(
                      body: HydrationRepositoryScope(
                        entries: hydration.entryRepository,
                        goals: hydration.goalRepository,
                        child: ProgressPage(
                          key: ValueKey(('combined', theme.brightness, scale)),
                          stepsRepository: stepsRepo,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final stepsSummaryStrip = find.byKey(
            const Key('steps_summary_strip'),
          );
          await _scrollProgressUntil(tester, stepsSummaryStrip);
          await tester.pumpAndSettle();
          expect(
            find.descendant(
              of: stepsSummaryStrip,
              matching: find.byType(AppCard),
            ),
            findsNothing,
          );
          final stepsTotalFinder = find.byKey(const Key('steps_summary_total'));
          final stepsTotalWidth = tester.getRect(stepsTotalFinder).width;

          final hydrationCard = find.byKey(
            const Key('progress_hydration_section'),
          );
          await _scrollProgressUntil(tester, hydrationCard);
          await tester.pumpAndSettle();

          final hydrationIcon = find.descendant(
            of: hydrationCard,
            matching: find.byIcon(Icons.water_drop_outlined),
          );
          final hydrationHeading = find.descendant(
            of: hydrationCard,
            matching: find.text('Hydration progress'),
          );
          expect(
            (tester.getCenter(hydrationIcon).dy -
                    tester.getCenter(hydrationHeading).dy)
                .abs(),
            lessThanOrEqualTo(1.0),
          );

          final hydrationSummaryStrip = find.byKey(
            const Key('hydration_summary_strip'),
          );
          await _scrollProgressUntil(tester, hydrationSummaryStrip);
          await tester.pumpAndSettle();
          expect(
            find.descendant(
              of: hydrationSummaryStrip,
              matching: find.byType(AppCard),
            ),
            findsNothing,
          );
          final totalIntakeRect = tester.getRect(
            find.byKey(const Key('hydration_summary_total')),
          );
          final avgRect = tester.getRect(
            find.byKey(const Key('hydration_summary_average')),
          );
          expect(totalIntakeRect.width, closeTo(avgRect.width, 1.0));
          expect(totalIntakeRect.width, closeTo(stepsTotalWidth, 1.0));
          expect(avgRect.top, greaterThan(totalIntakeRect.bottom - 1.0));
          expect(find.text('3,350 ml'), findsOneWidget);
          expect(
            find.text('Met current goal on 1 of 2 recorded days.'),
            findsOneWidget,
          );
          expect(
            tester
                .widget<Text>(
                  find.byKey(const Key('progress_hydration_over_target_note')),
                )
                .data,
            '1 recorded day exceeded the current goal.',
          );
          expect(
            tester
                .widget<Text>(
                  find.byKey(const Key('progress_hydration_goal_context')),
                )
                .data,
            'Current daily goal: 2,000 ml.',
          );
          expect(find.textContaining('not stored'), findsNothing);

          final chart = find.byKey(
            const Key('progress_hydration_history_chart'),
          );
          await _scrollProgressUntil(tester, chart);
          await tester.pumpAndSettle();
          final chartLabel = tester.getSemantics(chart).label;
          expect(chartLabel, contains('Daily hydration history (30 days)'));
          expect(chartLabel, contains('2,100 ml, current goal met'));
          expect(chartLabel, contains('1,250 ml, current goal not met'));
          expect(chartLabel, contains('Dashed target line at 2,000 ml'));
          expect(chartLabel, isNot(contains('not stored')));
          expect(find.text('Recent recorded days'), findsNothing);
          expect(
            find.byKey(Key('progress_hydration_day_$todayKey')),
            findsNothing,
          );
          expect(tester.takeException(), isNull);
        }

        // Verify selectable hydration chart readout preserves day details without HydrationPage navigation.
        final chartWidget = tester.widget<ProgressTimelineChart>(
          find.descendant(
            of: find.byKey(const Key('progress_hydration_section')),
            matching: find.byType(ProgressTimelineChart),
          ),
        );
        chartWidget.onBucketSelected!(chartWidget.series.buckets.last);
        await tester.pumpAndSettle();
        final todayReadout = tester.widget<Text>(
          find.byKey(const Key('progress_hydration_selected_readout')),
        );
        expect(todayReadout.data, contains('1,250 ml'));
        expect(todayReadout.data, contains('1 entry'));
        expect(todayReadout.data, isNot(contains('1 entries')));
        expect(todayReadout.data, contains('not met · 750 ml remaining'));
        expect(find.byType(HydrationPage), findsNothing);
        expect(tester.takeException(), isNull);
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    'Hydration empty period hides zero total and distinguishes unset from unavailable goals',
    (tester) async {
      final hydration = FakeHydrationRepository();
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: HydrationRepositoryScope(
                entries: hydration.entryRepository,
                goals: hydration.goalRepository,
                child: const ProgressPage(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _jumpToProgressSection(tester, 'Daily activity');

      expect(find.byKey(const Key('progress_hydration_empty')), findsOneWidget);
      expect(find.text('No recorded intake for this range.'), findsOneWidget);
      expect(find.text('Total 0 ml'), findsNothing);
      expect(find.text('0 ml'), findsNothing);
      expect(find.text('Not recorded'), findsNWidgets(3));
      expect(find.text('Goal not set'), findsOneWidget);
      expect(
        find.byKey(const Key('progress_hydration_goal_unavailable')),
        findsNothing,
      );

      hydration.readGoalFailure = HydrationFailureKind.unavailable;
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.dark,
            home: Scaffold(
              body: HydrationRepositoryScope(
                entries: hydration.entryRepository,
                goals: hydration.goalRepository,
                child: const ProgressPage(key: ValueKey('goal-unavailable')),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _jumpToProgressSection(tester, 'Daily activity');

      expect(
        find.byKey(const Key('progress_hydration_goal_unavailable')),
        findsOneWidget,
      );
      expect(find.text('Goal not set'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Hydration loading semantics and error retry preserve 48px target',
    (tester) async {
      final semanticsHandle = tester.ensureSemantics();
      try {
        final gate = Completer<void>();
        final hydration = FakeHydrationRepository()
          ..readHistoryFailure = HydrationFailureKind.unavailable;
        final gatedEntries = _GatedHydrationEntryRepository(
          hydration.entryRepository,
          gate,
        );

        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: AppTheme.light,
              home: Scaffold(
                body: HydrationRepositoryScope(
                  entries: gatedEntries,
                  goals: hydration.goalRepository,
                  child: const ProgressPage(),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        final loadingIndicator = find.byKey(
          const Key('progress_hydration_loading'),
        );
        await _scrollProgressUntil(tester, loadingIndicator, settle: false);

        expect(loadingIndicator, findsOneWidget);
        expect(
          find.bySemanticsLabel('Loading hydration progress'),
          findsOneWidget,
        );

        gate.complete();
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('progress_hydration_error')),
          findsOneWidget,
        );
        final retryButton = find.byKey(const Key('retry_progress_hydration'));
        expect(tester.getSize(retryButton).height, greaterThanOrEqualTo(48));

        hydration.readHistoryFailure = null;
        await tester.ensureVisible(retryButton);
        await tester.pumpAndSettle();
        await tester.tap(retryButton);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('progress_hydration_error')), findsNothing);
        expect(
          find.byKey(const Key('progress_hydration_empty')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    'Workout Analysis surfaces duration provenance exclusions while preserving activity history labels',
    (tester) async {
      final dumbbell = exercises.getBuiltInExerciseById(
        'incline_dumbbell_chest_press',
      )!;
      final now = DateTime.now().toUtc();
      final t1 = now.subtract(const Duration(days: 5));
      final t2 = now.subtract(const Duration(days: 4));
      final t3 = now.subtract(const Duration(days: 3));
      final t4 = now.subtract(const Duration(days: 2));
      final t5 = now.subtract(const Duration(days: 1));

      WorkoutAnalyticsRecord buildRecord({
        required String sessionId,
        required String entryId,
        required String setRecordId,
        required String name,
        required DateTime at,
        int? durationSeconds,
        required WorkoutDurationSource durationSource,
        required WorkoutLoadType loadType,
        required double loadValue,
        required WorkoutLoadUnit loadUnit,
        required WorkoutLoadBasis loadBasis,
        double? weightKg,
      }) {
        final workout = WorkoutSession(
          id: sessionId,
          ownerId: owner,
          name: name,
          startedAt: at,
          completedAt: at.add(const Duration(minutes: 30)),
          recordedDurationSeconds: durationSeconds,
          durationSource: durationSource,
          status: WorkoutSessionStatus.completed,
        );
        final workoutExercise = WorkoutSessionExercise(
          id: entryId,
          sessionId: sessionId,
          exercise: WorkoutExerciseReference(
            exerciseId: dumbbell.id,
            isCustom: false,
          ),
          order: 1,
          plannedSets: 1,
        );
        final workoutSet = WorkoutSet(
          id: setRecordId,
          ownerId: owner,
          sessionExerciseId: entryId,
          setNumber: 1,
          repetitions: 10,
          weightKg: weightKg,
          loadType: loadType,
          loadValue: loadValue,
          loadUnit: loadUnit,
          loadBasis: loadBasis,
          isCompleted: true,
          createdAt: at,
          updatedAt: at,
        );
        return WorkoutAnalyticsRecord(
          session: workout,
          exercise: workoutExercise,
          set: workoutSet,
          categoryId: dumbbell.categoryId,
        );
      }

      final events = StreamController<AuthSession>.broadcast();
      final authRepository = _ProgressAuthRepository(
        events.stream,
        initialUserId: owner,
      );
      final controller = AuthSessionController(authRepository);
      await controller.start();

      final repository = _ActivityWorkouts([
        buildRecord(
          sessionId: '123e4567-e89b-42d3-a456-426614175001',
          entryId: '123e4567-e89b-42d3-a456-426614175101',
          setRecordId: '123e4567-e89b-42d3-a456-426614175201',
          name: 'Timer Press',
          at: t1,
          durationSeconds: 1800,
          durationSource: WorkoutDurationSource.activeTimer,
          loadType: WorkoutLoadType.mass,
          loadValue: 20,
          loadUnit: WorkoutLoadUnit.kg,
          loadBasis: WorkoutLoadBasis.perHand,
          weightKg: 40,
        ),
        buildRecord(
          sessionId: '123e4567-e89b-42d3-a456-426614175002',
          entryId: '123e4567-e89b-42d3-a456-426614175102',
          setRecordId: '123e4567-e89b-42d3-a456-426614175202',
          name: 'User Press',
          at: t2,
          durationSeconds: 1200,
          durationSource: WorkoutDurationSource.userEntered,
          loadType: WorkoutLoadType.plateCount,
          loadValue: 4,
          loadUnit: WorkoutLoadUnit.plate,
          loadBasis: WorkoutLoadBasis.notApplicable,
          weightKg: null,
        ),
        buildRecord(
          sessionId: '123e4567-e89b-42d3-a456-426614175003',
          entryId: '123e4567-e89b-42d3-a456-426614175103',
          setRecordId: '123e4567-e89b-42d3-a456-426614175203',
          name: 'Estimated Press',
          at: t3,
          durationSeconds: 600,
          durationSource: WorkoutDurationSource.estimated,
          loadType: WorkoutLoadType.mass,
          loadValue: 30,
          loadUnit: WorkoutLoadUnit.kg,
          loadBasis: WorkoutLoadBasis.legacyUnspecified,
          weightKg: 30,
        ),
        buildRecord(
          sessionId: '123e4567-e89b-42d3-a456-426614175004',
          entryId: '123e4567-e89b-42d3-a456-426614175104',
          setRecordId: '123e4567-e89b-42d3-a456-426614175204',
          name: 'Legacy Press',
          at: t4,
          durationSeconds: 900,
          durationSource: WorkoutDurationSource.legacyUnspecified,
          loadType: WorkoutLoadType.bodyweight,
          loadValue: 0,
          loadUnit: WorkoutLoadUnit.none,
          loadBasis: WorkoutLoadBasis.notApplicable,
          weightKg: null,
        ),
        buildRecord(
          sessionId: '123e4567-e89b-42d3-a456-426614175005',
          entryId: '123e4567-e89b-42d3-a456-426614175105',
          setRecordId: '123e4567-e89b-42d3-a456-426614175205',
          name: 'No Duration Press',
          at: t5,
          durationSeconds: null,
          durationSource: WorkoutDurationSource.none,
          loadType: WorkoutLoadType.resistanceLevel,
          loadValue: 5,
          loadUnit: WorkoutLoadUnit.level,
          loadBasis: WorkoutLoadBasis.notApplicable,
          weightKg: null,
        ),
      ]);

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            home: Scaffold(
              body: AuthRepositoryScope(
                repository: authRepository,
                sessionController: controller,
                child: WorkoutRepositoryScope(
                  repositories: WorkoutRepositories(
                    templates: _ActivityTemplates(),
                    sessions: repository,
                    sets: _ActivitySets(const {}),
                  ),
                  child: ProgressPage(
                    repository: repository,
                    exercises: exercises,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _jumpToProgressSection(tester, 'Workouts');

      expect(find.text('Recorded duration'), findsNothing);
      expect(find.text('Average per week'), findsOneWidget);
      expect(
        find.byKey(const Key('analytics_duration_semantics_note')),
        findsNothing,
      );
      expect(
        find.text(
          'Duration metrics count active-timer and manual entries only.',
        ),
        findsNothing,
      );
      expect(
        find.byKey(const Key('analytics_duration_sources_toggle')),
        findsNothing,
      );
      expect(find.text('Duration sources'), findsNothing);
      expect(
        find.byKey(const Key('analytics_duration_excluded_summary')),
        findsNothing,
      );
      expect(
        find.text('Excluded: 1 estimated · 1 legacy unspecified'),
        findsNothing,
      );
      expect(
        find.byKey(const Key('analytics_duration_breakdown')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('analytics_strength_scope_note')),
        findsNothing,
      );
      expect(
        find.textContaining('Weekly average divides by elapsed days'),
        findsNothing,
      );
      expect(
        find.byKey(const Key('analytics_volume_semantics_note')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('analytics_exercise_selector')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('analytics_exercise_per_hand_note')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('analytics_exercise_non_mass_note')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('analytics_exercise_legacy_load_note')),
        findsNothing,
      );
      expect(find.text('Training volume'), findsNothing);
      expect(find.text('Sessions with duration'), findsNothing);
      expect(find.text('2 of 5'), findsNothing);

      for (final (sessionId, title, provenanceLabel) in const [
        (
          '123e4567-e89b-42d3-a456-426614175001',
          'Timer Press',
          'Completed workout · recorded 30 min',
        ),
        (
          '123e4567-e89b-42d3-a456-426614175002',
          'User Press',
          'Completed workout · recorded 20 min',
        ),
        (
          '123e4567-e89b-42d3-a456-426614175003',
          'Estimated Press',
          'Completed workout · estimated 10 min',
        ),
        (
          '123e4567-e89b-42d3-a456-426614175004',
          'Legacy Press',
          'Completed workout · saved 15 min',
        ),
        (
          '123e4567-e89b-42d3-a456-426614175005',
          'No Duration Press',
          'Completed workout · duration not recorded',
        ),
      ]) {
        final rowFinder = find.byKey(
          Key('progress_activity_workouts:$sessionId'),
        );
        await _scrollProgressUntil(tester, rowFinder);
        expect(rowFinder, findsOneWidget);
        expect(
          find.descendant(of: rowFinder, matching: find.text(title)),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: rowFinder,
            matching: find.textContaining(provenanceLabel),
          ),
          findsOneWidget,
        );
      }
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
      await events.close();
    },
  );

  testWidgets(
    'activity history clears stale rows on sign-out and reloads on account switch via auth session controller',
    (tester) async {
      final events = StreamController<AuthSession>.broadcast();
      final authRepository = _ProgressAuthRepository(
        events.stream,
        initialUserId: cardioTestOwner,
      );
      final controller = AuthSessionController(authRepository);
      await controller.start();
      final now = DateTime.now().toUtc();
      final activityTime = now.subtract(const Duration(hours: 2));
      const cardioId = '123e4567-e89b-42d3-a456-426614174801';
      final cardio = FakeCardioActivityRepository(
        initial: [
          _cardio(cardioId, CardioActivityType.running, date: activityTime),
        ],
      );

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: AuthRepositoryScope(
                repository: authRepository,
                sessionController: controller,
                child: CardioRepositoryScope(
                  repository: cardio,
                  child: const ProgressPage(),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final rowFinder = find.byKey(
        const Key('progress_activity_cardio:$cardioId'),
      );
      await _scrollProgressUntil(tester, rowFinder);
      expect(rowFinder, findsOneWidget);

      events.add(const AuthSession(AuthSessionStatus.unauthenticated));
      await tester.pumpAndSettle();
      expect(rowFinder, findsNothing);
      expect(find.text('Sign in to view activity history.'), findsOneWidget);

      events.add(
        const AuthSession(
          AuthSessionStatus.authenticated,
          userId: '123e4567-e89b-42d3-a456-426614174098',
        ),
      );
      await tester.pumpAndSettle();
      expect(rowFinder, findsNothing);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
      await events.close();
    },
  );

  testWidgets(
    'returning from cardio details opened via activity history refreshes cardio progress and activity history',
    (tester) async {
      final events = StreamController<AuthSession>.broadcast();
      final authRepository = _ProgressAuthRepository(
        events.stream,
        initialUserId: cardioTestOwner,
      );
      final controller = AuthSessionController(authRepository);
      await controller.start();
      final activityTime = DateTime.now().toUtc().subtract(
        const Duration(hours: 2),
      );
      const cardioId = '123e4567-e89b-42d3-a456-426614174802';
      final cardio = FakeCardioActivityRepository(
        initial: [
          _cardio(cardioId, CardioActivityType.swimming, date: activityTime),
        ],
      );

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: AuthRepositoryScope(
                repository: authRepository,
                sessionController: controller,
                child: CardioRepositoryScope(
                  repository: cardio,
                  child: const ProgressPage(),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final rowFinder = find.byKey(
        const Key('progress_activity_cardio:$cardioId'),
      );
      await _scrollProgressUntil(tester, rowFinder);
      final analyticsBefore = cardio.analyticsCalls;
      final listBefore = cardio.listCalls;

      await tester.ensureVisible(rowFinder);
      await tester.pumpAndSettle();
      await tester.tap(rowFinder);
      await _pumpSettleSafe(tester);
      expect(find.byType(CardioActivityDetailsPage), findsOneWidget);

      await tester.pageBack();
      await _pumpSettleSafe(tester);

      expect(cardio.analyticsCalls, greaterThan(analyticsBefore));
      expect(cardio.listCalls, greaterThan(listBefore));
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
      await events.close();
    },
  );

  testWidgets(
    'returning from workout details opened via activity history refreshes workout analytics and activity history',
    (tester) async {
      final events = StreamController<AuthSession>.broadcast();
      final authRepository = _ProgressAuthRepository(
        events.stream,
        initialUserId: owner,
      );
      final controller = AuthSessionController(authRepository);
      await controller.start();
      const exercises = LocalExerciseRepository();
      final workoutDate = DateTime.now().toUtc().subtract(
        const Duration(hours: 2),
      );
      final record = _record(
        exercises.getAllBuiltInExercises().first,
        date: workoutDate,
      );
      final workouts = _ActivityWorkouts([record]);
      final workoutExercise = record.exercise;
      final workoutSet = record.set;
      final exerciseSets = <String, List<WorkoutSet>>{
        if (workoutExercise != null && workoutSet != null)
          workoutExercise.id: [workoutSet],
      };

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: AuthRepositoryScope(
                repository: authRepository,
                sessionController: controller,
                child: WorkoutRepositoryScope(
                  repositories: WorkoutRepositories(
                    templates: _ActivityTemplates(),
                    sessions: workouts,
                    sets: _ActivitySets(exerciseSets),
                  ),
                  child: ProgressPage(
                    repository: workouts,
                    exercises: exercises,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await _pumpSettleSafe(tester);

      final rowFinder = find.byKey(
        Key('progress_activity_workouts:${record.session.id}'),
      );
      await _scrollProgressUntil(tester, rowFinder);
      final analyticsBefore = workouts.analyticsCalls;
      final historyBefore = workouts.historyCalls;

      await tester.ensureVisible(rowFinder);
      await _pumpSettleSafe(tester);
      await tester.tap(rowFinder);
      await _pumpSettleSafe(tester);
      expect(find.byType(WorkoutSessionDetailsPage), findsOneWidget);

      await tester.pageBack();
      await _pumpSettleSafe(tester);

      expect(workouts.analyticsCalls, greaterThan(analyticsBefore));
      expect(workouts.historyCalls, greaterThan(historyBefore));
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
      await events.close();
    },
  );

  testWidgets(
    'tapping nutrition activity history without FoodRepositoryScope shows unavailable feedback without throwing',
    (tester) async {
      final events = StreamController<AuthSession>.broadcast();
      final authRepository = _ProgressAuthRepository(
        events.stream,
        initialUserId: owner,
      );
      final controller = AuthSessionController(authRepository);
      await controller.start();
      final now = DateTime.now();
      final day = DateTime.utc(now.year, now.month, now.day);
      final created = DateTime.utc(day.year, day.month, day.day, 12);
      const mealId = '123e4567-e89b-42d3-a456-426614174803';
      final meal = MealEntry(
        id: mealId,
        ownerUserId: owner,
        foodId: 'oats',
        foodName: 'Oats',
        mealType: MealType.breakfast,
        calendarDate: day,
        quantityGrams: 80,
        nutrition: FoodNutrition(
          caloriesKcal: 300,
          proteinG: 10,
          carbohydratesG: 54,
          fatG: 5,
        ),
        createdAt: created,
        updatedAt: created,
      );

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: AuthRepositoryScope(
                repository: authRepository,
                sessionController: controller,
                child: ProgressPage(
                  mealRepository: _ActivityMeals(owner, [meal]),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final rowFinder = find.byKey(
        const Key('progress_activity_nutrition:$mealId'),
      );
      await _scrollProgressUntil(tester, rowFinder);
      await tester.ensureVisible(rowFinder);
      await tester.pumpAndSettle();
      await tester.tap(rowFinder);
      await tester.pumpAndSettle();

      expect(
        find.text('Daily meals are unavailable right now.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
      await events.close();
    },
  );

  testWidgets(
    'goal completion loads all-history weight goal even when ranged history fails',
    (tester) async {
      final now = DateTime.now();
      final today = DateTime.utc(now.year, now.month, now.day);
      final startDay = today.subtract(const Duration(days: 60));
      final audit = DateTime.utc(
        startDay.year,
        startDay.month,
        startDay.day,
        9,
      );
      final goal = WeightGoal(
        id: '123e4567-e89b-42d3-a456-426614174900',
        ownerUserId: owner,
        targetWeightKg: 70,
        goalCreatedOn: startDay,
        createdAt: audit,
        updatedAt: audit,
      );
      final records = _GoalTestWeightRecords(
        records: [
          WeightRecord(
            id: '123e4567-e89b-42d3-a456-426614174901',
            ownerUserId: owner,
            weightKg: 80,
            measuredOn: startDay,
            createdAt: audit,
            updatedAt: audit,
          ),
          WeightRecord(
            id: '123e4567-e89b-42d3-a456-426614174902',
            ownerUserId: owner,
            weightKg: 75,
            measuredOn: today,
            createdAt: audit,
            updatedAt: audit,
          ),
        ],
        failRangedHistory: true,
      );
      final weightRepositories = WeightRepositories(
        records: records,
        goals: _GoalTestWeightGoals(goal),
        authenticatedUserId: () => owner,
      );

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: ProgressPage(weightRepositories: weightRepositories),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await _jumpToProgressSection(tester, 'Goal completion');
      await _scrollProgressUntil(
        tester,
        find.byType(WeightProgressSummaryCard),
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('progress_weight_snapshot')),
          matching: find.text('75.00 kg'),
        ),
        findsOneWidget,
      );
      expect(find.text('Chosen target: 70.00 kg'), findsOneWidget);
      expect(find.text('Start: 80.00 kg'), findsOneWidget);
      expect(find.text('5.00 kg above your target'), findsOneWidget);
      expect(find.text('Moved toward target: +5.00 kg'), findsOneWidget);
      expect(find.text('50% · Loss goal'), findsOneWidget);
      expect(
        find.text('Weight progress is temporarily unavailable. Please retry.'),
        findsOneWidget,
      );
      expect(find.text('Retry weight progress'), findsOneWidget);
      expect(
        find.text('Goal direction is unavailable from the saved history.'),
        findsNothing,
      );
      expect(find.text('No measurements in this period.'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'sign-out clears stale weight goal tracking and marks goal state unavailable',
    (tester) async {
      final events = StreamController<AuthSession>.broadcast();
      final authRepository = _ProgressAuthRepository(
        events.stream,
        initialUserId: owner,
      );
      final controller = AuthSessionController(authRepository);
      await controller.start();
      final now = DateTime.now();
      final today = DateTime.utc(now.year, now.month, now.day);
      final startDay = today.subtract(const Duration(days: 7));
      final audit = DateTime.utc(
        startDay.year,
        startDay.month,
        startDay.day,
        9,
      );
      final weightRepositories = WeightRepositories(
        records: _GoalTestWeightRecords(
          records: [
            WeightRecord(
              id: '123e4567-e89b-42d3-a456-426614174911',
              ownerUserId: owner,
              weightKg: 80,
              measuredOn: startDay,
              createdAt: audit,
              updatedAt: audit,
            ),
            WeightRecord(
              id: '123e4567-e89b-42d3-a456-426614174912',
              ownerUserId: owner,
              weightKg: 75,
              measuredOn: today,
              createdAt: audit,
              updatedAt: audit,
            ),
          ],
        ),
        goals: _GoalTestWeightGoals(
          WeightGoal(
            id: '123e4567-e89b-42d3-a456-426614174910',
            ownerUserId: owner,
            targetWeightKg: 70,
            goalCreatedOn: startDay,
            createdAt: audit,
            updatedAt: audit,
          ),
        ),
        authenticatedUserId: () => owner,
      );

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: AuthRepositoryScope(
                repository: authRepository,
                sessionController: controller,
                child: ProgressPage(weightRepositories: weightRepositories),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await _jumpToProgressSection(tester, 'Goal completion');
      await _scrollProgressUntil(
        tester,
        find.byType(WeightProgressSummaryCard),
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('progress_weight_snapshot')),
          matching: find.text('75.00 kg'),
        ),
        findsOneWidget,
      );
      expect(find.text('Chosen target: 70.00 kg'), findsOneWidget);
      expect(find.text('Start: 80.00 kg'), findsOneWidget);
      expect(find.text('5.00 kg above your target'), findsOneWidget);

      events.add(const AuthSession(AuthSessionStatus.unauthenticated));
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byKey(const Key('progress_weight_snapshot')),
          matching: find.text('75.00 kg'),
        ),
        findsNothing,
      );
      expect(find.text('Chosen target: 70.00 kg'), findsNothing);
      expect(find.text('Start: 80.00 kg'), findsNothing);
      expect(find.text('5.00 kg above your target'), findsNothing);
      expect(find.text('Moved toward target: +5.00 kg'), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const Key('progress_weight_snapshot')),
          matching: find.text('Not recorded'),
        ),
        findsOneWidget,
      );
      final unavailableGoalText = find.byKey(
        const Key('progress_weight_goal_unavailable'),
      );
      expect(unavailableGoalText, findsOneWidget);
      expect(
        tester.widget<Text>(unavailableGoalText).data,
        'Weight goal is unavailable. Your saved target could not be checked.',
      );
      expect(
        find.text('Goal direction is unavailable from the saved history.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
      await events.close();
    },
  );

  testWidgets(
    'goal completion hides retry buttons when source repositories are null',
    (tester) async {
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: const Scaffold(body: ProgressPage()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await _jumpToProgressSection(tester, 'Goal completion');
      final section = find.byKey(const Key('progress_goal_completion'));
      expect(
        find.descendant(
          of: section,
          matching: find.textContaining('History is unavailable'),
        ),
        findsNWidgets(3),
      );
      expect(
        find.descendant(of: section, matching: find.text('Retry')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('goal_completion_weight_retry')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('goal_completion_weight_group')),
        findsNothing,
      );
      expect(
        find.descendant(
          of: section,
          matching: find.text('Long-term weight goal'),
        ),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'photo detail return refreshes activity history only after mutation',
    (tester) async {
      final events = StreamController<AuthSession>.broadcast();
      final authRepository = _ProgressAuthRepository(
        events.stream,
        initialUserId: owner,
      );
      final controller = AuthSessionController(authRepository);
      await controller.start();
      final now = DateTime.now();
      final today = DateTime.utc(now.year, now.month, now.day);
      const photoId = '123e4567-e89b-42d3-a456-426614174950';
      final photo = _progressTestPhoto(photoId, owner, today);
      final metadata = _ProgressTestPhotoMetadata([photo])
        ..ownerId = () => controller.userId;
      final storage = _ProgressTestPhotoStorage();
      final photoRepos = ProgressPhotoRepositories(
        metadata: metadata,
        storage: storage,
        authenticatedUserId: () => controller.userId,
      );

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: AuthRepositoryScope(
                repository: authRepository,
                sessionController: controller,
                child: ProgressPhotoRepositoryScope(
                  repositories: photoRepos,
                  child: const ProgressPage(),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final rowFinder = find.byKey(
        const Key('progress_activity_photos:$photoId'),
      );
      await _scrollProgressUntil(tester, rowFinder);
      await tester.ensureVisible(rowFinder);
      await tester.pumpAndSettle();
      final callsBeforeOpen = metadata.pageCalls;

      await tester.tap(rowFinder);
      await tester.pumpAndSettle();
      expect(find.text('Photo details'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(metadata.pageCalls, callsBeforeOpen);

      await tester.tap(rowFinder);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Photo actions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete photo'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(metadata.pageCalls, greaterThan(callsBeforeOpen));
      expect(rowFinder, findsNothing);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
      await events.close();
    },
  );

  testWidgets(
    'sign-out clears cached photo URLs and reuses no stale URL across accounts',
    (tester) async {
      final events = StreamController<AuthSession>.broadcast();
      final authRepository = _ProgressAuthRepository(
        events.stream,
        initialUserId: owner,
      );
      final controller = AuthSessionController(authRepository);
      await controller.start();
      final ownerChanges = StreamController<String?>.broadcast();
      final now = DateTime.now();
      final today = DateTime.utc(now.year, now.month, now.day);
      const photoId = '123e4567-e89b-42d3-a456-426614174951';
      final photo = _progressTestPhoto(photoId, owner, today);
      final metadata = _ProgressTestPhotoMetadata([photo])
        ..ownerId = () => controller.userId;
      final storage = _ProgressTestPhotoStorage()
        ..nextUrl = 'https://private.invalid/session-1';
      final photoRepos = ProgressPhotoRepositories(
        metadata: metadata,
        storage: storage,
        authenticatedUserId: () => controller.userId,
        authenticatedUserChanges: ownerChanges.stream,
      );

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: AuthRepositoryScope(
                repository: authRepository,
                sessionController: controller,
                child: ProgressPhotoRepositoryScope(
                  repositories: photoRepos,
                  child: const ProgressPage(),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final rowFinder = find.byKey(
        const Key('progress_activity_photos:$photoId'),
      );
      await _scrollProgressUntil(tester, rowFinder);
      await tester.ensureVisible(rowFinder);
      await tester.pumpAndSettle();
      await tester.tap(rowFinder);
      await tester.pumpAndSettle();
      final callsAfterFirstOpen = storage.urlCalls;
      expect(callsAfterFirstOpen, greaterThanOrEqualTo(1));
      await tester.pageBack();
      await tester.pumpAndSettle();

      events.add(const AuthSession(AuthSessionStatus.unauthenticated));
      ownerChanges.add(null);
      await tester.pumpAndSettle();

      storage.nextUrl = 'https://private.invalid/session-2';
      events.add(
        const AuthSession(AuthSessionStatus.authenticated, userId: owner),
      );
      ownerChanges.add(owner);
      await tester.pumpAndSettle();

      await _scrollProgressUntil(tester, rowFinder);
      await tester.ensureVisible(rowFinder);
      await tester.pumpAndSettle();
      await tester.tap(rowFinder);
      await tester.pumpAndSettle();
      expect(storage.urlCalls, greaterThan(callsAfterFirstOpen));
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
      await ownerChanges.close();
      await events.close();
    },
  );

  testWidgets(
    'ProgressPage follows live ProgressPhotoRepositoryScope swap and removal',
    (tester) async {
      final events = StreamController<AuthSession>.broadcast();
      final authRepository = _ProgressAuthRepository(
        events.stream,
        initialUserId: owner,
      );
      final controller = AuthSessionController(authRepository);
      await controller.start();
      final now = DateTime.now();
      final today = DateTime.utc(now.year, now.month, now.day);
      const photoAId = '123e4567-e89b-42d3-a456-426614174960';
      const photoBId = '123e4567-e89b-42d3-a456-426614174961';
      final metadataA = _ProgressTestPhotoMetadata([
        _progressTestPhoto(photoAId, owner, today),
      ])..ownerId = () => controller.userId;
      final metadataB = _ProgressTestPhotoMetadata([
        _progressTestPhoto(photoBId, owner, today),
      ])..ownerId = () => controller.userId;
      final repoA = ProgressPhotoRepositories(
        metadata: metadataA,
        storage: _ProgressTestPhotoStorage(),
        authenticatedUserId: () => controller.userId,
      );
      final repoB = ProgressPhotoRepositories(
        metadata: metadataB,
        storage: _ProgressTestPhotoStorage(),
        authenticatedUserId: () => controller.userId,
      );

      Widget harness(ProgressPhotoRepositories? repos) => _reducedMotionApp(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: AuthRepositoryScope(
              repository: authRepository,
              sessionController: controller,
              child: ProgressPhotoRepositoryScope(
                repositories: repos,
                child: const ProgressPage(),
              ),
            ),
          ),
        ),
      );

      await tester.pumpWidget(harness(repoA));
      await tester.pumpAndSettle();
      expect(metadataA.pageCalls, greaterThanOrEqualTo(1));

      await tester.pumpWidget(harness(repoB));
      await tester.pumpAndSettle();
      expect(metadataB.pageCalls, greaterThanOrEqualTo(1));
      final rowB = find.byKey(const Key('progress_activity_photos:$photoBId'));
      await _scrollProgressUntil(tester, rowB);
      await tester.ensureVisible(rowB);
      await tester.pumpAndSettle();
      await tester.tap(rowB);
      await tester.pumpAndSettle();
      expect(find.text('Photo details'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.pumpWidget(harness(null));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('progress_photo_section')), findsNothing);
      expect(find.byKey(const Key('progress_jump_photos')), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
      await events.close();
    },
  );

  testWidgets(
    'throwing steps and hydration repositories clear loading cleanly',
    (tester) async {
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: ProgressPage(
                repository: _Analytics(const []),
                stepsRepository: _ThrowingStepsRepository(),
                hydrationRepository: _ThrowingHydrationEntryRepository(),
                hydrationGoalRepository: _ThrowingHydrationGoalRepository(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await _jumpToProgressSection(tester, 'Daily activity');
      expect(
        find.text(
          'Daily step progress is temporarily unavailable. Please retry.',
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          'Hydration progress is temporarily unavailable. Please retry.',
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'ProgressPage propagates visible flag to activity history and photo sections',
    (tester) async {
      final events = StreamController<AuthSession>.broadcast();
      final authRepository = _ProgressAuthRepository(
        events.stream,
        initialUserId: owner,
      );
      final controller = AuthSessionController(authRepository);
      await controller.start();
      final photoRepos = ProgressPhotoRepositories(
        metadata: _ProgressTestPhotoMetadata(const []),
        storage: _ProgressTestPhotoStorage(),
        authenticatedUserId: () => controller.userId,
      );

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: AuthRepositoryScope(
                repository: authRepository,
                sessionController: controller,
                child: ProgressPhotoRepositoryScope(
                  repositories: photoRepos,
                  child: const ProgressPage(visible: false),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final historyFinder = find.byType(ProgressActivityHistorySection);
      await _scrollProgressUntil(tester, historyFinder);
      expect(
        tester.widget<ProgressActivityHistorySection>(historyFinder).visible,
        isFalse,
      );

      final photosFinder = find.byType(ProgressPhotoSection);
      await _scrollProgressUntil(tester, photosFinder);
      expect(
        tester.widget<ProgressPhotoSection>(photosFinder).visible,
        isFalse,
      );
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
      await events.close();
    },
  );

  testWidgets(
    'hydration history failure preserves configured goal, null goal, and goal failure states in Goal Completion',
    (tester) async {
      final now = DateTime(2026, 12, 10, 12);
      final today = DateTime.utc(2026, 12, 10);
      final hydration = FakeHydrationRepository()
        ..goal = HydrationGoal(
          userId: hydrationUiOwner,
          targetMl: 2000,
          createdAt: today,
          updatedAt: today,
        )
        ..records.add(
          HydrationEntry(
            id: '123e4567-e89b-42d3-a456-426614174801',
            userId: hydrationUiOwner,
            amountMl: 2200,
            consumedDate: today,
            consumedAt: today.add(const Duration(hours: 10)),
            createdAt: today,
            updatedAt: today,
          ),
        )
        ..readHistoryFailure = HydrationFailureKind.unavailable;

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: ProgressPage(
                clock: () => now,
                hydrationRepository: hydration.entryRepository,
                hydrationGoalRepository: hydration.goalRepository,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final section = find.byKey(const Key('progress_goal_completion'));
      expect(
        find.descendant(
          of: section,
          matching: find.text('Hydration: target 2,000 ml'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: section,
          matching: find.text('Hydration: not configured.'),
        ),
        findsNothing,
      );

      // Missing goal + history failure still reports not configured.
      hydration.goal = null;
      final hydrationRetry = find
          .descendant(of: section, matching: find.text('Retry'))
          .first;
      await _scrollProgressUntil(tester, hydrationRetry);
      await tester.tap(hydrationRetry);
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: section,
          matching: find.text('Hydration: not configured.'),
        ),
        findsOneWidget,
      );

      // Goal failure + history failure reports target unavailable.
      hydration.readGoalFailure = HydrationFailureKind.unavailable;
      final retryAfterGoalClear = find
          .descendant(of: section, matching: find.text('Retry'))
          .first;
      await _scrollProgressUntil(tester, retryAfterGoalClear);
      await tester.tap(retryAfterGoalClear);
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: section,
          matching: find.text('Hydration: target unavailable.'),
        ),
        findsOneWidget,
      );

      // Recovery restores adherence and goal completion.
      hydration
        ..readGoalFailure = null
        ..readHistoryFailure = null
        ..goal = HydrationGoal(
          userId: hydrationUiOwner,
          targetMl: 2000,
          createdAt: today,
          updatedAt: today,
        );
      final recoveryRetry = find
          .descendant(of: section, matching: find.text('Retry'))
          .first;
      await _scrollProgressUntil(tester, recoveryRetry);
      await tester.tap(recoveryRetry);
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const Key('goal_completion_hydration')),
          matching: find.text('1 of 1 day met'),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'sign-out clears goal completion user data and shows unauthenticated state until next sign-in',
    (tester) async {
      final now = DateTime(2026, 12, 10, 12);
      final today = DateTime.utc(2026, 12, 10);
      const userB = '123e4567-e89b-42d3-a456-426614174999';
      final events = StreamController<AuthSession>.broadcast();
      final authRepository = _ProgressAuthRepository(
        events.stream,
        initialUserId: hydrationUiOwner,
      );
      final controller = AuthSessionController(authRepository);
      await controller.start();

      final meals = _GoalCompletionMealRepository(
        ownerProvider: () => controller.userId,
        entries: [
          MealEntry(
            id: '123e4567-e89b-42d3-a456-426614174810',
            ownerUserId: hydrationUiOwner,
            foodId: 'oats',
            foodName: 'Oats',
            mealType: MealType.breakfast,
            calendarDate: today,
            quantityGrams: 100,
            nutrition: FoodNutrition(
              caloriesKcal: 1800,
              proteinG: 160,
              carbohydratesG: 180,
              fatG: 45,
            ),
            createdAt: today,
            updatedAt: today,
          ),
          MealEntry(
            id: '123e4567-e89b-42d3-a456-426614174811',
            ownerUserId: userB,
            foodId: 'rice',
            foodName: 'Rice',
            mealType: MealType.lunch,
            calendarDate: today,
            quantityGrams: 100,
            nutrition: FoodNutrition(
              caloriesKcal: 1500,
              proteinG: 90,
              carbohydratesG: 190,
              fatG: 40,
            ),
            createdAt: today,
            updatedAt: today,
          ),
        ],
      );
      final nutritionGoals = _GoalCompletionNutritionGoalsRepository(
        ownerProvider: () => controller.userId,
        goalsByOwner: {
          hydrationUiOwner: NutritionGoals(
            userId: hydrationUiOwner,
            dailyCaloriesKcal: 2000,
            dailyProteinG: 150,
            dailyCarbohydratesG: 200,
            dailyFatG: 50,
            createdAt: today,
            updatedAt: today,
          ),
          userB: NutritionGoals(
            userId: userB,
            dailyCaloriesKcal: 1700,
            dailyProteinG: 120,
            dailyCarbohydratesG: 180,
            dailyFatG: 45,
            createdAt: today,
            updatedAt: today,
          ),
        },
      );
      final hydration = FakeHydrationRepository()
        ..goal = HydrationGoal(
          userId: hydrationUiOwner,
          targetMl: 2000,
          createdAt: today,
          updatedAt: today,
        )
        ..records.add(
          HydrationEntry(
            id: '123e4567-e89b-42d3-a456-426614174812',
            userId: hydrationUiOwner,
            amountMl: 2000,
            consumedDate: today,
            consumedAt: today.add(const Duration(hours: 9)),
            createdAt: today,
            updatedAt: today,
          ),
        );
      final steps = FakeDailyStepsRepository(now: now)
        ..goal = StepGoal(
          userId: hydrationUiOwner,
          dailyTarget: 8000,
          createdAt: today,
          updatedAt: today,
        )
        ..records[formatStepsDate(today)] = DailyStepRecord(
          id: '123e4567-e89b-42d3-a456-426614174813',
          ownerUserId: hydrationUiOwner,
          calendarDate: today,
          stepCount: 8500,
          source: StepRecordingSource.manual,
          createdAt: today,
          updatedAt: today,
        );

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: AuthRepositoryScope(
                repository: authRepository,
                sessionController: controller,
                child: ProgressPage(
                  clock: () => now,
                  mealRepository: meals,
                  nutritionGoalsRepository: nutritionGoals,
                  hydrationRepository: hydration.entryRepository,
                  hydrationGoalRepository: hydration.goalRepository,
                  stepsRepository: steps,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final goalSection = find.byKey(const Key('progress_goal_completion'));
      expect(
        find.descendant(
          of: find.byKey(const Key('goal_completion_calories')),
          matching: find.text('0 of 1 day met'),
        ),
        findsOneWidget,
      );

      events.add(const AuthSession(AuthSessionStatus.unauthenticated));
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: goalSection,
          matching: find.text('Sign in to view goal completion.'),
        ),
        findsNWidgets(3),
      );
      expect(
        find.descendant(
          of: goalSection,
          matching: find.text('No recorded days'),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: goalSection,
          matching: find.text('Target unavailable'),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: goalSection,
          matching: find.textContaining('0 of 30 days'),
        ),
        findsNothing,
      );
      expect(
        find.descendant(of: goalSection, matching: find.text('Retry')),
        findsNothing,
      );
      expect(
        find.descendant(
          of: goalSection,
          matching: find.text('Manage nutrition goals'),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: goalSection,
          matching: find.text('Manage hydration goal'),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: goalSection,
          matching: find.text('Manage step goal'),
        ),
        findsNothing,
      );

      // Re-signing in as userB loads userB's nutrition targets instead of stale userA targets.
      events.add(
        const AuthSession(AuthSessionStatus.authenticated, userId: userB),
      );
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byKey(const Key('goal_completion_calories')),
          matching: find.text('Target: ≥ 1,700 kcal'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: goalSection,
          matching: find.textContaining('2,000 ml'),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: goalSection,
          matching: find.textContaining('8,000'),
        ),
        findsNothing,
      );
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
      await events.close();
    },
  );

  testWidgets(
    'weight all-history failure suppresses profile fallback while keeping selected-range snapshot and retry recovery',
    (tester) async {
      final now = DateTime(2026, 12, 10, 12);
      final today = DateTime.utc(2026, 12, 10);
      final goalStart = today.subtract(const Duration(days: 60));
      final goal = WeightGoal(
        id: '123e4567-e89b-42d3-a456-426614174820',
        ownerUserId: owner,
        targetWeightKg: 70,
        goalCreatedOn: goalStart,
        createdAt: goalStart,
        updatedAt: goalStart,
      );
      final records = _GoalTestWeightRecords(
        records: [
          WeightRecord(
            id: '123e4567-e89b-42d3-a456-426614174821',
            ownerUserId: owner,
            weightKg: 80,
            measuredOn: goalStart,
            createdAt: goalStart,
            updatedAt: goalStart,
          ),
          WeightRecord(
            id: '123e4567-e89b-42d3-a456-426614174822',
            ownerUserId: owner,
            weightKg: 75,
            measuredOn: today,
            createdAt: today,
            updatedAt: today,
          ),
        ],
        failAllHistory: true,
      );
      final weightRepos = WeightRepositories(
        records: records,
        goals: _GoalTestWeightGoals(goal),
        authenticatedUserId: () => owner,
      );
      final profileRepos = ProfileDataRepositories(
        profile: _GoalTestProfileRepo(owner),
        fitnessProfile: _GoalTestFitnessProfileRepo(
          owner,
          FitnessProfile(
            userId: owner,
            currentWeightKg: 84,
            preferredWeightUnit: WeightUnit.kg,
            createdAt: goalStart,
            updatedAt: goalStart,
          ),
        ),
        fitnessTargets: _GoalTestFitnessTargetsRepo(owner),
      );

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: ProfileRepositoryScope(
                repositories: profileRepos,
                child: ProgressPage(
                  clock: () => now,
                  weightRepositories: weightRepos,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await _scrollProgressUntil(
        tester,
        find.byType(WeightProgressSummaryCard),
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('progress_weight_snapshot')),
          matching: find.text('75.00 kg'),
        ),
        findsOneWidget,
      );
      expect(find.text('Chosen target: 70.00 kg'), findsOneWidget);
      expect(
        find.byKey(const Key('progress_weight_goal_history_unavailable')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('progress_weight_goal_start')), findsNothing);
      expect(find.textContaining('84.00'), findsNothing);
      expect(find.textContaining('Log a weight measurement'), findsNothing);
      expect(
        find.text('Goal direction is unavailable from the saved history.'),
        findsOneWidget,
      );

      records.failAllHistory = false;
      final retry = find.byKey(const Key('progress_weight_goal_history_retry'));
      await _scrollProgressUntil(tester, retry);
      await tester.tap(retry);
      await tester.pumpAndSettle();

      expect(find.text('Start: 80.00 kg'), findsOneWidget);
      expect(find.text('5.00 kg above your target'), findsOneWidget);
      expect(find.text('50% · Loss goal'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'clock snapshot stays consistent across 7-day range and refreshes across midnight without shifting range',
    (tester) async {
      var currentClock = DateTime(2026, 12, 10, 23, 55);
      final day1 = DateTime.utc(2026, 12, 10);
      final steps = FakeDailyStepsRepository(now: currentClock)
        ..goal = StepGoal(
          userId: fakeStepsOwner,
          dailyTarget: 8000,
          createdAt: day1,
          updatedAt: day1,
        )
        ..records[formatStepsDate(day1)] = DailyStepRecord(
          id: '123e4567-e89b-42d3-a456-426614174830',
          ownerUserId: fakeStepsOwner,
          calendarDate: day1,
          stepCount: 9000,
          source: StepRecordingSource.manual,
          createdAt: day1,
          updatedAt: day1,
        );

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: ProgressPage(
                clock: () => currentClock,
                stepsRepository: steps,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final sevenDaysRange = find.byKey(const Key('analytics_range_sevenDays'));
      await _scrollProgressUntil(tester, sevenDaysRange);
      await tester.tap(sevenDaysRange);
      await tester.pumpAndSettle();

      final stepsRow = find.byKey(const Key('goal_completion_steps'));
      expect(
        find.descendant(
          of: stepsRow,
          matching: find.text(
            '1 met · 0 not met · 6 unrecorded (14% of 7 days)',
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('goal_completion_range_cap_note')),
        findsNothing,
      );
      expect(find.text('7 days vs current targets'), findsOneWidget);
      expect(steps.requestedRanges.last.$2, DateTime.utc(2026, 12, 10));

      currentClock = DateTime(2026, 12, 11, 0, 5);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(steps.requestedRanges.last.$2, DateTime.utc(2026, 12, 11));
      expect(tester.widget<ChoiceChip>(sevenDaysRange).selected, isTrue);
      expect(find.text('7 days vs current targets'), findsOneWidget);
      expect(
        find.byKey(const Key('goal_completion_range_cap_note')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Manage hydration goal opens HydrationGoalFormPage, updates target, refreshes Goal Completion, and preserves selected range',
    (tester) async {
      final now = DateTime(2026, 12, 10, 12);
      final today = DateTime.utc(2026, 12, 10);
      final hydration = FakeHydrationRepository()
        ..goal = HydrationGoal(
          userId: hydrationUiOwner,
          targetMl: 2000,
          createdAt: today,
          updatedAt: today,
        )
        ..records.add(
          HydrationEntry(
            id: '123e4567-e89b-42d3-a456-426614174840',
            userId: hydrationUiOwner,
            amountMl: 2200,
            consumedDate: today,
            consumedAt: today.add(const Duration(hours: 10)),
            createdAt: today,
            updatedAt: today,
          ),
        );

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: ProgressPage(
                clock: () => now,
                hydrationRepository: hydration.entryRepository,
                hydrationGoalRepository: hydration.goalRepository,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final thirtyDaysRange = find.byKey(
        const Key('analytics_range_thirtyDays'),
      );
      expect(tester.widget<ChoiceChip>(thirtyDaysRange).selected, isTrue);

      final section = find.byKey(const Key('progress_goal_completion'));
      final hydrationRow = find.byKey(const Key('goal_completion_hydration'));
      expect(
        find.descendant(
          of: section,
          matching: find.text('30 days vs current targets'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: hydrationRow,
          matching: find.text('Target: ≥ 2,000 ml'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: hydrationRow,
          matching: find.text('1 of 1 day met'),
        ),
        findsOneWidget,
      );

      final manageButton = find.descendant(
        of: section,
        matching: find.text('Manage hydration goal'),
      );
      await _scrollProgressUntil(tester, manageButton);
      await tester.tap(manageButton);
      await tester.pumpAndSettle();

      expect(find.byType(HydrationGoalFormPage), findsOneWidget);
      expect(find.byType(HydrationPage), findsNothing);
      expect(find.text('2,000 ml'), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('hydration_goal_field')),
        '2750',
      );
      await tester.tap(find.byKey(const Key('save_hydration_goal')));
      await tester.pumpAndSettle();

      expect(find.byType(HydrationGoalFormPage), findsNothing);
      expect(hydration.goal?.targetMl, 2750);
      expect(
        find.descendant(
          of: section,
          matching: find.text('30 days vs current targets'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: hydrationRow,
          matching: find.text('Target: ≥ 2,750 ml'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: hydrationRow,
          matching: find.text('0 of 1 day met'),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'canceling HydrationGoalFormPage from Progress leaves goal unchanged and preserves selected range',
    (tester) async {
      final now = DateTime(2026, 12, 10, 12);
      final today = DateTime.utc(2026, 12, 10);
      final hydration = FakeHydrationRepository()
        ..goal = HydrationGoal(
          userId: hydrationUiOwner,
          targetMl: 2000,
          createdAt: today,
          updatedAt: today,
        );

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: ProgressPage(
                clock: () => now,
                hydrationRepository: hydration.entryRepository,
                hydrationGoalRepository: hydration.goalRepository,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final sevenDaysRange = find.byKey(const Key('analytics_range_sevenDays'));
      await _scrollProgressUntil(tester, sevenDaysRange);
      await tester.tap(sevenDaysRange);
      await tester.pumpAndSettle();

      final section = find.byKey(const Key('progress_goal_completion'));
      expect(
        find.descendant(
          of: section,
          matching: find.text('7 days vs current targets'),
        ),
        findsOneWidget,
      );

      final manageButton = find.descendant(
        of: section,
        matching: find.text('Manage hydration goal'),
      );
      await _scrollProgressUntil(tester, manageButton);
      await tester.tap(manageButton);
      await tester.pumpAndSettle();

      expect(find.byType(HydrationGoalFormPage), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('hydration_goal_field')),
        '3500',
      );
      await tester.tap(find.byKey(const Key('cancel_hydration_goal')));
      await tester.pumpAndSettle();

      expect(hydration.goalUpdateCalls, 0);
      expect(hydration.goal?.targetMl, 2000);
      expect(tester.widget<ChoiceChip>(sevenDaysRange).selected, isTrue);
      expect(
        find.descendant(
          of: section,
          matching: find.text('7 days vs current targets'),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('goal_completion_range_cap_note')),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('goal_completion_hydration')),
          matching: find.text('Target: ≥ 2,000 ml'),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'hydration goal remains readable and manageable when daily history repository is null',
    (tester) async {
      final now = DateTime(2026, 12, 10, 12);
      final today = DateTime.utc(2026, 12, 10);
      final hydration = FakeHydrationRepository()
        ..goal = HydrationGoal(
          userId: hydrationUiOwner,
          targetMl: 2000,
          createdAt: today,
          updatedAt: today,
        );

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: ProgressPage(
                clock: () => now,
                hydrationRepository: null,
                hydrationGoalRepository: hydration.goalRepository,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final section = find.byKey(const Key('progress_goal_completion'));
      expect(
        find.descendant(
          of: section,
          matching: find.text('Hydration: target 2,000 ml'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: section,
          matching: find.text('Hydration: target unavailable.'),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: section,
          matching: find.text(
            'History is unavailable; completion cannot be verified.',
          ),
        ),
        findsWidgets,
      );
      // Missing history repository must not offer a non-functional Retry action.
      expect(
        find.descendant(of: section, matching: find.text('Retry')),
        findsNothing,
      );

      final manageButton = find.descendant(
        of: section,
        matching: find.text('Manage hydration goal'),
      );
      expect(manageButton, findsOneWidget);
      await _scrollProgressUntil(tester, manageButton);
      await tester.tap(manageButton);
      await tester.pumpAndSettle();

      expect(find.byType(HydrationGoalFormPage), findsOneWidget);
      expect(find.byType(HydrationPage), findsNothing);
      await tester.enterText(
        find.byKey(const Key('hydration_goal_field')),
        '2500',
      );
      await tester.tap(find.byKey(const Key('save_hydration_goal')));
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: section,
          matching: find.text('Hydration: target 2,500 ml'),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'hydration goal remains manageable after page-1 history failure and saving refreshes displayed target',
    (tester) async {
      final now = DateTime(2026, 12, 10, 12);
      final today = DateTime.utc(2026, 12, 10);
      final hydration = FakeHydrationRepository()
        ..goal = HydrationGoal(
          userId: hydrationUiOwner,
          targetMl: 2000,
          createdAt: today,
          updatedAt: today,
        )
        ..readHistoryFailure = HydrationFailureKind.unavailable;

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: ProgressPage(
                clock: () => now,
                hydrationRepository: hydration.entryRepository,
                hydrationGoalRepository: hydration.goalRepository,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final section = find.byKey(const Key('progress_goal_completion'));
      expect(
        find.descendant(
          of: section,
          matching: find.text('Hydration: target 2,000 ml'),
        ),
        findsOneWidget,
      );

      final manageButton = find.descendant(
        of: section,
        matching: find.text('Manage hydration goal'),
      );
      await _scrollProgressUntil(tester, manageButton);
      await tester.tap(manageButton);
      await tester.pumpAndSettle();

      expect(find.byType(HydrationGoalFormPage), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('hydration_goal_field')),
        '2600',
      );
      await tester.tap(find.byKey(const Key('save_hydration_goal')));
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: section,
          matching: find.text('Hydration: target 2,600 ml'),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Manage hydration goal is hidden when hydration goal repository is null',
    (tester) async {
      final now = DateTime(2026, 12, 10, 12);
      final hydration = FakeHydrationRepository();

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: ProgressPage(
                clock: () => now,
                hydrationRepository: hydration.entryRepository,
                hydrationGoalRepository: null,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final section = find.byKey(const Key('progress_goal_completion'));
      expect(
        find.descendant(
          of: section,
          matching: find.text('Manage hydration goal'),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: section,
          matching: find.text(
            'Target unavailable; completion is not assessed.',
          ),
        ),
        findsWidgets,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Manage hydration goal does not reload previous user data if session signs out while editor is open',
    (tester) async {
      final now = DateTime(2026, 12, 10, 12);
      final today = DateTime.utc(2026, 12, 10);
      final events = StreamController<AuthSession>.broadcast();
      final authRepository = _ProgressAuthRepository(
        events.stream,
        initialUserId: hydrationUiOwner,
      );
      final controller = AuthSessionController(authRepository);
      await controller.start();

      final hydration = FakeHydrationRepository()
        ..goal = HydrationGoal(
          userId: hydrationUiOwner,
          targetMl: 2000,
          createdAt: today,
          updatedAt: today,
        );

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: AuthRepositoryScope(
                repository: authRepository,
                sessionController: controller,
                child: ProgressPage(
                  clock: () => now,
                  hydrationRepository: null,
                  hydrationGoalRepository: hydration.goalRepository,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final section = find.byKey(const Key('progress_goal_completion'));
      final manageButton = find.descendant(
        of: section,
        matching: find.text('Manage hydration goal'),
      );
      await _scrollProgressUntil(tester, manageButton);
      await tester.tap(manageButton);
      await tester.pumpAndSettle();

      expect(find.byType(HydrationGoalFormPage), findsOneWidget);

      events.add(const AuthSession(AuthSessionStatus.unauthenticated));
      await tester.pump();
      await tester.enterText(
        find.byKey(const Key('hydration_goal_field')),
        '2900',
      );
      await tester.tap(find.byKey(const Key('save_hydration_goal')));
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: section,
          matching: find.text('Sign in to view goal completion.'),
        ),
        findsNWidgets(3),
      );
      expect(
        find.descendant(of: section, matching: find.textContaining('2,900 ml')),
        findsNothing,
      );
      expect(
        find.descendant(
          of: section,
          matching: find.text('Manage hydration goal'),
        ),
        findsNothing,
      );
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
      await events.close();
    },
  );

  testWidgets(
    'Goal Completion follows shared 7 and 30 day windows without its own selector, reuses 30-day Long-term data without extra queries, and uses bounded 30-day queries when Long-term is 7 days',
    (tester) async {
      final now = DateTime(2026, 12, 10, 12);
      final today = DateTime.utc(2026, 12, 10);
      final day14 = today.subtract(const Duration(days: 14));
      final day35 = today.subtract(const Duration(days: 35));

      final meals = _GoalCompletionMealRepository(
        ownerProvider: () => hydrationUiOwner,
        entries: [
          MealEntry(
            id: '123e4567-e89b-42d3-a456-426614174860',
            ownerUserId: hydrationUiOwner,
            foodId: 'oats',
            foodName: 'Oats',
            mealType: MealType.breakfast,
            calendarDate: today,
            quantityGrams: 100,
            nutrition: FoodNutrition(
              caloriesKcal: 611,
              proteinG: 40,
              carbohydratesG: 80,
              fatG: 15,
            ),
            createdAt: today,
            updatedAt: today,
          ),
          MealEntry(
            id: '123e4567-e89b-42d3-a456-426614174861',
            ownerUserId: hydrationUiOwner,
            foodId: 'lunch',
            foodName: 'Lunch',
            mealType: MealType.lunch,
            calendarDate: day14,
            quantityGrams: 100,
            nutrition: FoodNutrition(
              caloriesKcal: 1200,
              proteinG: 160,
              carbohydratesG: 120,
              fatG: 30,
            ),
            createdAt: day14,
            updatedAt: day14,
          ),
          MealEntry(
            id: '123e4567-e89b-42d3-a456-426614174862',
            ownerUserId: hydrationUiOwner,
            foodId: 'old',
            foodName: 'Old meal',
            mealType: MealType.dinner,
            calendarDate: day35,
            quantityGrams: 100,
            nutrition: FoodNutrition(
              caloriesKcal: 1900,
              proteinG: 160,
              carbohydratesG: 200,
              fatG: 50,
            ),
            createdAt: day35,
            updatedAt: day35,
          ),
        ],
      );
      final nutritionGoals = _GoalCompletionNutritionGoalsRepository(
        ownerProvider: () => hydrationUiOwner,
        goalsByOwner: {
          hydrationUiOwner: NutritionGoals(
            userId: hydrationUiOwner,
            dailyCaloriesKcal: 1900,
            dailyProteinG: 150,
            dailyCarbohydratesG: null,
            dailyFatG: null,
            createdAt: today,
            updatedAt: today,
          ),
        },
      );
      final hydration = FakeHydrationRepository()
        ..goal = HydrationGoal(
          userId: hydrationUiOwner,
          targetMl: 2000,
          createdAt: today,
          updatedAt: today,
        )
        ..records.addAll([
          HydrationEntry(
            id: '123e4567-e89b-42d3-a456-426614174863',
            userId: hydrationUiOwner,
            amountMl: 2200,
            consumedDate: today,
            consumedAt: today.add(const Duration(hours: 9)),
            createdAt: today,
            updatedAt: today,
          ),
          HydrationEntry(
            id: '123e4567-e89b-42d3-a456-426614174864',
            userId: hydrationUiOwner,
            amountMl: 2400,
            consumedDate: day14,
            consumedAt: day14.add(const Duration(hours: 9)),
            createdAt: day14,
            updatedAt: day14,
          ),
        ]);
      final steps = FakeDailyStepsRepository(now: now)
        ..goal = StepGoal(
          userId: hydrationUiOwner,
          dailyTarget: 8000,
          createdAt: today,
          updatedAt: today,
        )
        ..records[formatStepsDate(today)] = DailyStepRecord(
          id: '123e4567-e89b-42d3-a456-426614174865',
          ownerUserId: hydrationUiOwner,
          calendarDate: today,
          stepCount: 9000,
          source: StepRecordingSource.manual,
          createdAt: today,
          updatedAt: today,
        )
        ..records[formatStepsDate(day14)] = DailyStepRecord(
          id: '123e4567-e89b-42d3-a456-426614174866',
          ownerUserId: hydrationUiOwner,
          calendarDate: day14,
          stepCount: 8500,
          source: StepRecordingSource.manual,
          createdAt: day14,
          updatedAt: day14,
        );

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: ProgressPage(
                clock: () => now,
                mealRepository: meals,
                nutritionGoalsRepository: nutritionGoals,
                hydrationRepository: hydration.entryRepository,
                hydrationGoalRepository: hydration.goalRepository,
                stepsRepository: steps,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Only the shared selector exists, defaulting to 30 days.
      final longTermSelector = find.byKey(
        const Key('progress_long_term_range_selector'),
      );
      expect(
        find.descendant(of: longTermSelector, matching: find.text('7 days')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: longTermSelector, matching: find.text('30 days')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: longTermSelector, matching: find.text('90 days')),
        findsNothing,
      );
      expect(
        find.descendant(
          of: longTermSelector,
          matching: find.text('All history'),
        ),
        findsNothing,
      );
      final thirtyDaysShared = find.byKey(
        const Key('analytics_range_thirtyDays'),
      );
      final sevenDaysShared = find.byKey(
        const Key('analytics_range_sevenDays'),
      );
      expect(tester.widget<ChoiceChip>(thirtyDaysShared).selected, isTrue);
      expect(tester.widget<ChoiceChip>(sevenDaysShared).selected, isFalse);

      final goalSection = find.byKey(const Key('progress_goal_completion'));
      expect(
        find.byKey(const Key('goal_completion_range_selector')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('goal_completion_range_sevenDays')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('goal_completion_range_thirtyDays')),
        findsNothing,
      );
      expect(
        find.descendant(of: goalSection, matching: find.byType(ChoiceChip)),
        findsNothing,
      );
      expect(
        find.descendant(
          of: goalSection,
          matching: find.text('30 days vs current targets'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('goal_completion_calories')),
          matching: find.text('0 of 2 days met'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('goal_completion_calories')),
          matching: find.text(
            '0 met · 2 not met · 28 unrecorded (7% of 30 days)',
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('goal_completion_steps')),
          matching: find.text('2 of 2 days met'),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('goal_completion_steps_window_bar')),
        findsOneWidget,
      );
      final expectedThirtyFrom = DateTime.utc(2026, 11, 11);
      final expectedSevenFrom = DateTime.utc(2026, 12, 4);
      expect(
        meals.requestedRanges.where(
          (bounds) => bounds.$1 == expectedThirtyFrom && bounds.$2 == today,
        ),
        hasLength(1),
      );
      expect(
        steps.requestedRanges.where(
          (bounds) => bounds.$1 == expectedThirtyFrom && bounds.$2 == today,
        ),
        hasLength(1),
      );

      // Switching the shared selector to 7 days updates Goal Completion without extra 30-day queries.
      final mealCallsBeforeSeven = meals.listCalls;
      final mealRangesBeforeSeven = meals.requestedRanges.length;
      final hydrationCallsBeforeSeven = hydration.historyCalls;
      final stepsCallsBeforeSeven = steps.listCalls;
      final stepsRangesBeforeSeven = steps.requestedRanges.length;
      await _scrollProgressUntil(tester, sevenDaysShared);
      await tester.tap(sevenDaysShared);
      await tester.pumpAndSettle();

      final newMealRanges = meals.requestedRanges.sublist(
        mealRangesBeforeSeven,
      );
      final newStepsRanges = steps.requestedRanges.sublist(
        stepsRangesBeforeSeven,
      );
      expect(
        newMealRanges.where(
          (bounds) => bounds.$1 == expectedSevenFrom && bounds.$2 == today,
        ),
        hasLength(1),
      );
      expect(
        newMealRanges.where(
          (bounds) => bounds.$1 == expectedThirtyFrom && bounds.$2 == today,
        ),
        isEmpty,
      );
      expect(
        newStepsRanges.where(
          (bounds) => bounds.$1 == expectedSevenFrom && bounds.$2 == today,
        ),
        hasLength(1),
      );
      expect(
        newStepsRanges.where(
          (bounds) => bounds.$1 == expectedThirtyFrom && bounds.$2 == today,
        ),
        isEmpty,
      );
      expect(meals.listCalls - mealCallsBeforeSeven, lessThanOrEqualTo(2));
      expect(
        hydration.historyCalls - hydrationCallsBeforeSeven,
        allOf(greaterThan(0), lessThanOrEqualTo(2)),
      );
      expect(steps.listCalls - stepsCallsBeforeSeven, lessThanOrEqualTo(2));
      expect(tester.widget<ChoiceChip>(sevenDaysShared).selected, isTrue);
      expect(
        find.descendant(
          of: goalSection,
          matching: find.text('7 days vs current targets'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('goal_completion_calories')),
          matching: find.text('0 of 1 day met'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('goal_completion_calories')),
          matching: find.text(
            '0 met · 1 not met · 6 unrecorded (14% of 7 days)',
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('goal_completion_steps')),
          matching: find.text('1 of 1 day met'),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('goal_completion_steps_day_indicators')),
        findsOneWidget,
      );
      expect(find.text('7 days · recorded entries'), findsOneWidget);

      // Switching back to 30 days restores Goal Completion to 30 days with shared bounds.
      final mealRangesBeforeThirty = meals.requestedRanges.length;
      final stepsRangesBeforeThirty = steps.requestedRanges.length;
      await _scrollProgressUntil(tester, thirtyDaysShared);
      await tester.tap(thirtyDaysShared);
      await tester.pumpAndSettle();

      expect(
        meals.requestedRanges
            .sublist(mealRangesBeforeThirty)
            .where(
              (bounds) => bounds.$1 == expectedThirtyFrom && bounds.$2 == today,
            ),
        hasLength(1),
      );
      expect(
        steps.requestedRanges
            .sublist(stepsRangesBeforeThirty)
            .where(
              (bounds) => bounds.$1 == expectedThirtyFrom && bounds.$2 == today,
            ),
        hasLength(1),
      );
      expect(tester.widget<ChoiceChip>(thirtyDaysShared).selected, isTrue);
      expect(
        find.descendant(
          of: goalSection,
          matching: find.text('30 days vs current targets'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('goal_completion_steps')),
          matching: find.text('2 of 2 days met'),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('goal_completion_steps_window_bar')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  group('Contextual section navigation motion', () {
    testWidgets(
      'animates visibility transitions cleanly when motion is enabled',
      (tester) async {
        tester.view.physicalSize = const Size(412, 840);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          FitTrackMotionScope(
            config: const FitTrackMotionConfig(reducedMotion: false),
            child: MaterialApp(
              theme: AppTheme.light,
              home: Scaffold(
                body: ProgressPage(
                  repository: _Analytics([_record(exercise)]),
                  exercises: exercises,
                ),
              ),
            ),
          ),
        );
        await _pumpSettleSafe(tester);

        final listFinder = find.byKey(const Key('progress_analytics_list'));
        final jumpButton = find.byKey(const Key('progress_jump_to_section'));
        final transitionFinder = find.byKey(
          const Key('progress_contextual_navigation_transition'),
        );

        expect(
          find.byKey(const Key('progress_contextual_navigation_hidden')),
          findsOneWidget,
        );
        expect(jumpButton, findsNothing);

        // Scroll downward past the top threshold: stays hidden.
        await tester.drag(listFinder, const Offset(0, -420));
        await _pumpSettleSafe(tester);
        expect(jumpButton, findsNothing);

        // Scroll upward to trigger animated reveal.
        await tester.drag(listFinder, const Offset(0, 120));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 90));
        expect(transitionFinder, findsOneWidget);
        final fadeIn = tester.widget<FadeTransition>(
          find.descendant(
            of: transitionFinder,
            matching: find.byType(FadeTransition),
          ),
        );
        final slideIn = tester.widget<SlideTransition>(
          find.descendant(
            of: transitionFinder,
            matching: find.byType(SlideTransition),
          ),
        );
        expect(fadeIn.opacity.value, greaterThan(0));
        expect(fadeIn.opacity.value, lessThan(1));
        expect(slideIn.position.value.dy, lessThan(0));
        expect(slideIn.position.value.dy, greaterThan(-1));

        await tester.pump(const Duration(milliseconds: 220));
        expect(fadeIn.opacity.value, 1.0);
        expect(slideIn.position.value, Offset.zero);
        expect(jumpButton, findsOneWidget);

        // Scroll downward to trigger animated hide.
        await tester.drag(listFinder, const Offset(0, -180));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 90));
        expect(transitionFinder, findsOneWidget);
        final fadeOut = tester.widget<FadeTransition>(
          find.descendant(
            of: transitionFinder,
            matching: find.byType(FadeTransition),
          ),
        );
        expect(fadeOut.opacity.value, greaterThan(0));
        expect(fadeOut.opacity.value, lessThan(1));

        await tester.pump(const Duration(milliseconds: 220));
        expect(
          find.byKey(const Key('progress_contextual_navigation_hidden')),
          findsOneWidget,
        );
        expect(jumpButton, findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'reduced-motion settings avoid unnecessary animated transitions',
      (tester) async {
        tester.view.physicalSize = const Size(412, 840);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: AppTheme.light,
              home: Scaffold(
                body: ProgressPage(
                  repository: _Analytics([_record(exercise)]),
                  exercises: exercises,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final listFinder = find.byKey(const Key('progress_analytics_list'));
        final jumpButton = find.byKey(const Key('progress_jump_to_section'));
        final transitionFinder = find.byKey(
          const Key('progress_contextual_navigation_transition'),
        );
        final visibleFinder = find.byKey(
          const Key('progress_contextual_navigation_visible'),
        );

        expect(jumpButton, findsNothing);
        expect(transitionFinder, findsNothing);

        await tester.drag(listFinder, const Offset(0, -420));
        await tester.pumpAndSettle();
        expect(jumpButton, findsNothing);

        // Upward scroll reveals immediately with no transition wrapper.
        await tester.drag(listFinder, const Offset(0, 120));
        await tester.pump();
        expect(visibleFinder, findsOneWidget);
        expect(transitionFinder, findsNothing);
        expect(jumpButton, findsOneWidget);
        expect(tester.getRect(jumpButton).top, greaterThanOrEqualTo(0));
        expect(tester.getRect(jumpButton).top, lessThan(40));

        // Downward scroll hides immediately with no transition wrapper.
        await tester.drag(listFinder, const Offset(0, -180));
        await tester.pump();
        expect(jumpButton, findsNothing);
        expect(transitionFinder, findsNothing);
        expect(
          find.byKey(const Key('progress_contextual_navigation_hidden')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'hysteresis prevents flickering during small scroll changes and reversals',
      (tester) async {
        tester.view.physicalSize = const Size(412, 840);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: AppTheme.light,
              home: Scaffold(
                body: ProgressPage(
                  repository: _Analytics([_record(exercise)]),
                  exercises: exercises,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final listFinder = find.byKey(const Key('progress_analytics_list'));
        final jumpButton = find.byKey(const Key('progress_jump_to_section'));
        final scrollable = tester.state<ScrollableState>(
          find
              .descendant(of: listFinder, matching: find.byType(Scrollable))
              .first,
        );

        // Move well past the top threshold while hidden.
        scrollable.position.jumpTo(500);
        await tester.pumpAndSettle();
        expect(jumpButton, findsNothing);

        // Small upward/downward jitter below the 24 px threshold must not reveal.
        for (var i = 0; i < 3; i++) {
          scrollable.position.jumpTo(488);
          await tester.pump();
          expect(jumpButton, findsNothing);
          scrollable.position.jumpTo(500);
          await tester.pump();
          expect(jumpButton, findsNothing);
        }

        // Intentional upward scroll beyond threshold reveals the control.
        scrollable.position.jumpTo(460);
        await tester.pump();
        expect(jumpButton, findsOneWidget);

        // Small downward/upward jitter below the 24 px threshold must not hide.
        for (var i = 0; i < 3; i++) {
          scrollable.position.jumpTo(472);
          await tester.pump();
          expect(jumpButton, findsOneWidget);
          scrollable.position.jumpTo(460);
          await tester.pump();
          expect(jumpButton, findsOneWidget);
        }

        // Intentional downward scroll beyond threshold hides the control.
        scrollable.position.jumpTo(500);
        await tester.pump();
        expect(jumpButton, findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'programmatic section jumps keep navigation stable during animation and restore contextual scrolling afterward',
      (tester) async {
        tester.view.physicalSize = const Size(412, 840);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          FitTrackMotionScope(
            config: const FitTrackMotionConfig(reducedMotion: false),
            child: MaterialApp(
              theme: AppTheme.light,
              home: Scaffold(
                body: ProgressPage(
                  repository: _Analytics([_record(exercise)]),
                  exercises: exercises,
                ),
              ),
            ),
          ),
        );
        await _pumpSettleSafe(tester);

        final listFinder = find.byKey(const Key('progress_analytics_list'));
        final jumpButton = find.byKey(const Key('progress_jump_to_section'));

        // Reveal contextual navigation via normal downward then upward scroll.
        await tester.drag(listFinder, const Offset(0, -320));
        await _pumpSettleSafe(tester);
        await tester.drag(listFinder, const Offset(0, 100));
        await _pumpSettleSafe(tester);
        expect(jumpButton, findsOneWidget);

        // Open menu and trigger a downward programmatic jump to Workouts.
        await tester.tap(jumpButton);
        await _pumpSettleSafe(tester);
        await tester.tap(find.byKey(const Key('progress_jump_workouts')));
        await tester.pump();

        // Mid-animation: downward programmatic scroll must not hide the bar.
        await tester.pump(const Duration(milliseconds: 120));
        expect(jumpButton, findsOneWidget);

        // After programmatic jump finishes: bar stays available and section is clear.
        await _pumpSettleSafe(tester);
        expect(jumpButton, findsOneWidget);
        expect(
          find.descendant(of: jumpButton, matching: find.text('Workouts')),
          findsOneWidget,
        );
        expect(
          tester.getRect(find.text('Workout analysis')).top,
          greaterThanOrEqualTo(tester.getRect(jumpButton).bottom),
        );

        // Subsequent manual downward scroll restores normal contextual hiding.
        await tester.drag(listFinder, const Offset(0, -180));
        await _pumpSettleSafe(tester);
        expect(jumpButton, findsNothing);

        // Reveal again and jump back to Weekly progress at the top.
        await tester.drag(listFinder, const Offset(0, 120));
        await _pumpSettleSafe(tester);
        expect(jumpButton, findsOneWidget);
        await tester.tap(jumpButton);
        await _pumpSettleSafe(tester);
        await tester.tap(
          find.byKey(const Key('progress_jump_weekly_progress')),
        );
        await tester.pump();

        // Mid-animation: stays available during its own scroll animation.
        await tester.pump(const Duration(milliseconds: 100));
        expect(jumpButton, findsOneWidget);

        // After arriving at the top: contextual navigation hides cleanly.
        await _pumpSettleSafe(tester);
        await _pumpSettleSafe(tester);
        expect(jumpButton, findsNothing);
        expect(find.text('Weekly progress'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Progress page viewport-aware and async-ready card entrance animation', () {
    Future<void> pumpFullProgressPage(
      WidgetTester tester, {
      Completer<void>? weeklyHydrationGate,
      Completer<void>? workoutGate,
      Completer<void>? weightGate,
      Completer<void>? mealGate,
      Completer<void>? hydrationGate,
      Completer<void>? photoGate,
      bool visible = true,
      int refreshVersion = 0,
      bool wrapInTickerMode = false,
      bool? reducedMotion = false,
      bool disableAnimations = false,
      ThemeData? theme,
      double textScale = 1.0,
      Key? pageKey,
      AuthSessionController? sessionController,
      _ProgressAuthRepository? auth,
      Stream<AuthSession>? authEvents,
      _Analytics? workoutsRepo,
      FakeDailyStepsRepository? stepsRepo,
      FakeHydrationRepository? hydrationRepo,
    }) async {
      final now = DateTime.now();
      final today = DateTime.utc(now.year, now.month, now.day);
      final startDay = today.subtract(const Duration(days: 5));
      final audit = DateTime.utc(today.year, today.month, today.day, 9);

      final ownedEvents =
          authEvents ?? StreamController<AuthSession>.broadcast().stream;
      final effectiveAuth =
          auth ?? _ProgressAuthRepository(ownedEvents, initialUserId: owner);
      AuthSessionController effectiveSession;
      if (sessionController != null) {
        effectiveSession = sessionController;
      } else {
        effectiveSession = AuthSessionController(effectiveAuth);
        await effectiveSession.start();
        addTearDown(effectiveSession.dispose);
      }

      final innerHydration = FakeHydrationRepository()
        ..goal = HydrationGoal(
          userId: owner,
          targetMl: 2000,
          createdAt: audit,
          updatedAt: audit,
        )
        ..records.add(
          HydrationEntry(
            id: '123e4567-e89b-42d3-a456-426614174886',
            userId: owner,
            amountMl: 2100,
            consumedDate: today,
            consumedAt: audit,
            createdAt: audit,
            updatedAt: audit,
          ),
        );
      final effectiveHydrationRepo = hydrationRepo ?? innerHydration;
      final effectiveHydrationEntries = hydrationGate == null
          ? effectiveHydrationRepo.entryRepository
          : _GatedHydrationEntryRepository(
              effectiveHydrationRepo.entryRepository,
              hydrationGate,
            );
      final weeklyHydrationEntries = weeklyHydrationGate == null
          ? null
          : _GatedHydrationEntryRepository(
              effectiveHydrationRepo.entryRepository,
              weeklyHydrationGate,
            );

      final weeklyRepo = HomeDashboardRepository(
        currentUserId: () => owner,
        hydrationEntries: weeklyHydrationEntries,
      );
      addTearDown(weeklyRepo.dispose);

      final activityTimestamp = startDay.add(const Duration(hours: 9));
      final effectiveWorkouts =
          workoutsRepo ??
          (_Analytics([_record(exercise, date: activityTimestamp)])
            ..analyticsGate = workoutGate);

      final cardioRepo = FakeCardioActivityRepository(
        ownerId: owner,
        clock: () => now,
        initial: [
          _cardio(
            '123e4567-e89b-42d3-a456-426614174880',
            CardioActivityType.running,
            ownerUserId: owner,
            date: activityTimestamp,
            distance: 5.0,
            calories: 320,
          ),
        ],
      );
      final meals = _GoalCompletionMealRepository(
        ownerProvider: () => owner,
        entries: [
          MealEntry(
            id: '123e4567-e89b-42d3-a456-426614174881',
            ownerUserId: owner,
            foodId: 'oats',
            foodName: 'Oats',
            mealType: MealType.breakfast,
            calendarDate: today,
            quantityGrams: 100,
            nutrition: FoodNutrition(
              caloriesKcal: 650,
              proteinG: 35,
              carbohydratesG: 90,
              fatG: 14,
            ),
            createdAt: audit,
            updatedAt: audit,
          ),
        ],
      )..gate = mealGate;

      final nutritionGoals = _GoalCompletionNutritionGoalsRepository(
        ownerProvider: () => owner,
        goalsByOwner: {
          owner: NutritionGoals(
            userId: owner,
            dailyCaloriesKcal: 2000,
            dailyProteinG: 150,
            dailyCarbohydratesG: null,
            dailyFatG: null,
            createdAt: audit,
            updatedAt: audit,
          ),
        },
      );
      final weightRepositories = WeightRepositories(
        records: _GoalTestWeightRecords(
          records: [
            WeightRecord(
              id: '123e4567-e89b-42d3-a456-426614174882',
              ownerUserId: owner,
              weightKg: 78,
              measuredOn: startDay,
              createdAt: audit,
              updatedAt: audit,
            ),
            WeightRecord(
              id: '123e4567-e89b-42d3-a456-426614174883',
              ownerUserId: owner,
              weightKg: 76,
              measuredOn: today,
              createdAt: audit,
              updatedAt: audit,
            ),
          ],
        )..gate = weightGate,
        goals: _GoalTestWeightGoals(
          WeightGoal(
            id: '123e4567-e89b-42d3-a456-426614174884',
            ownerUserId: owner,
            targetWeightKg: 72,
            goalCreatedOn: startDay,
            createdAt: audit,
            updatedAt: audit,
          ),
        ),
        authenticatedUserId: () => owner,
      );
      final effectiveStepsRepo =
          stepsRepo ??
          (FakeDailyStepsRepository(now: now)
            ..goal = StepGoal(
              userId: owner,
              dailyTarget: 8000,
              createdAt: audit,
              updatedAt: audit,
            )
            ..records[formatStepsDate(today)] = DailyStepRecord(
              id: '123e4567-e89b-42d3-a456-426614174885',
              ownerUserId: owner,
              calendarDate: today,
              stepCount: 8400,
              source: StepRecordingSource.manual,
              createdAt: audit,
              updatedAt: audit,
            ));

      final photoRepo = ProgressPhotoRepositories(
        metadata: _ProgressTestPhotoMetadata([
          _progressTestPhoto(
            '123e4567-e89b-42d3-a456-426614174887',
            owner,
            today,
          ),
        ])..pageGate = photoGate,
        storage: _ProgressTestPhotoStorage(),
        authenticatedUserId: () => owner,
      );

      Widget app = FitTrackMotionScope(
        config: FitTrackMotionConfig(reducedMotion: reducedMotion),
        child: MaterialApp(
          theme: theme ?? AppTheme.light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: disableAnimations,
              textScaler: TextScaler.linear(textScale),
            ),
            child: child!,
          ),
          home: Scaffold(
            body: AuthRepositoryScope(
              repository: effectiveAuth,
              sessionController: effectiveSession,
              child: ProgressPhotoRepositoryScope(
                repositories: photoRepo,
                child: ProgressPage(
                  key: pageKey,
                  clock: () => now,
                  weeklyRepository: weeklyRepo,
                  repository: effectiveWorkouts,
                  exercises: exercises,
                  cardioRepository: cardioRepo,
                  mealRepository: meals,
                  nutritionGoalsRepository: nutritionGoals,
                  weightRepositories: weightRepositories,
                  stepsRepository: effectiveStepsRepo,
                  hydrationRepository: effectiveHydrationEntries,
                  hydrationGoalRepository:
                      effectiveHydrationRepo.goalRepository,
                  visible: visible,
                  refreshVersion: refreshVersion,
                ),
              ),
            ),
          ),
        ),
      );
      if (wrapInTickerMode) {
        app = TickerMode(enabled: visible, child: app);
      }
      await tester.pumpWidget(app);
    }

    double opacityOfWrapper(WidgetTester tester, Finder entranceWrapper) {
      final fade = tester.widget<FadeTransition>(
        find
            .descendant(
              of: entranceWrapper,
              matching: find.byType(FadeTransition),
            )
            .first,
      );
      expect(fade.alwaysIncludeSemantics, isTrue);
      return fade.opacity.value;
    }

    double translateYOfWrapper(WidgetTester tester, Finder entranceWrapper) {
      final transforms = find.descendant(
        of: entranceWrapper,
        matching: find.byType(Transform),
      );
      final translate = tester.widget<Transform>(transforms.first);
      expect(
        translate.transform.storage[0],
        closeTo(1.0, 0.0001),
        reason: 'Progress entrance must not apply scaling',
      );
      return translate.transform.getTranslation().y;
    }

    Finder entranceOfCard(Finder card) =>
        find.ancestor(of: card, matching: find.byType(FitTrackEntranceItem));

    Finder entranceInside(Finder hostOrSection) => find.descendant(
      of: hostOrSection,
      matching: find.byType(FitTrackEntranceItem),
    );

    testWidgets(
      '1-2. initial viewport section enters once while below-the-fold sections remain deferred until scrolled into view',
      (tester) async {
        await pumpFullProgressPage(tester);
        // Resolve initial async section futures while only WeeklyProgressSection is in viewport.
        await tester.pump();

        expect(find.byType(FitTrackEntranceHost), findsNothing);
        expect(find.byType(FitTrackViewportEntranceHost), findsWidgets);

        final weeklyFinder = find.byKey(const Key('progress_weekly_overview'));
        final weeklyEntrance = entranceInside(weeklyFinder);
        expect(weeklyEntrance, findsOneWidget);
        expect(
          find.ancestor(
            of: find.byKey(const Key('weekly_progress_header_motion_host')),
            matching: find.byType(FitTrackEntranceItem),
          ),
          findsNothing,
          reason: 'Already-visible Weekly card header stays steady when loading completes onscreen.',
        );

        final offscreenCards = <Finder>[
          find.byKey(const Key('progress_goal_completion')),
          find.byKey(const Key('progress_weight_snapshot')),
          find.byType(WorkoutFrequencyChartCard),
          find.byKey(const Key('cardio_activity_chart')),
          find.byKey(const Key('progress_nutrition_section')),
          find.byKey(const Key('progress_daily_steps_section')),
          find.byKey(const Key('progress_hydration_section')),
          find.byKey(const Key('progress_activity_history_section')),
          find.byKey(const Key('progress_photo_section')),
        ];

        // Initially visible Weekly body starts at 0.0 -> animates -> settles;
        // every offscreen section must remain unstarted at opacity 0.0 & offset 10.0.
        expect(opacityOfWrapper(tester, weeklyEntrance), 0.0);
        for (final card in offscreenCards) {
          final wrapper = entranceOfCard(card);
          expect(wrapper, findsOneWidget);
          expect(opacityOfWrapper(tester, wrapper), 0.0);
          expect(translateYOfWrapper(tester, wrapper), 10.0);
        }

        // Advance past the old 750ms window (1000ms total) while still at top.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));
        expect(opacityOfWrapper(tester, weeklyEntrance), greaterThan(0.0));
        expect(opacityOfWrapper(tester, weeklyEntrance), lessThan(1.0));
        await tester.pump(const Duration(milliseconds: 880));
        expect(opacityOfWrapper(tester, weeklyEntrance), 1.0);
        expect(translateYOfWrapper(tester, weeklyEntrance), 0.0);

        for (final card in offscreenCards) {
          final wrapper = entranceOfCard(card);
          expect(
            opacityOfWrapper(tester, wrapper),
            0.0,
            reason:
                'Offscreen section $card must not consume entrance before scroll reveal.',
          );
          expect(translateYOfWrapper(tester, wrapper), 10.0);
        }

        // Scroll each section into view one by one and verify deliberate 10px + fade entrance.
        var observedScrollReveals = 0;
        for (final card in offscreenCards) {
          final wrapper = entranceOfCard(card);
          final wasUnstarted = opacityOfWrapper(tester, wrapper) == 0.0;
          await _scrollProgressUntil(tester, card, settle: false);
          if (wasUnstarted) {
            observedScrollReveals++;
            expect(opacityOfWrapper(tester, wrapper), 0.0);
            expect(translateYOfWrapper(tester, wrapper), 10.0);
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 120));
            expect(opacityOfWrapper(tester, wrapper), greaterThan(0.0));
            expect(opacityOfWrapper(tester, wrapper), lessThan(1.0));
            expect(translateYOfWrapper(tester, wrapper), greaterThan(0.0));
            expect(translateYOfWrapper(tester, wrapper), lessThan(10.0));
            await tester.pump(const Duration(milliseconds: 350));
          } else {
            await tester.pump(const Duration(milliseconds: 450));
          }
          expect(opacityOfWrapper(tester, wrapper), 1.0);
          expect(translateYOfWrapper(tester, wrapper), 0.0);
        }
        expect(observedScrollReveals, greaterThanOrEqualTo(5));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '3. async section resolving after viewport reveal enters cleanly without hiding or flashing its header or loading indicator',
      (tester) async {
        final weeklyGate = Completer<void>();
        final workoutGate = Completer<void>();
        final hydrationGate = Completer<void>();

        await pumpFullProgressPage(
          tester,
          weeklyHydrationGate: weeklyGate,
          workoutGate: workoutGate,
          hydrationGate: hydrationGate,
        );
        await tester.pump();
        // Wait well past 750ms while gates remain open.
        await tester.pump(const Duration(milliseconds: 1000));

        // Top section (Weekly) is loading in viewport: header & spinner remain steady (opacity 1).
        expect(
          find.byKey(const Key('weekly_progress_header_motion_host')),
          findsOneWidget,
        );
        expect(
          find.ancestor(
            of: find.byKey(const Key('weekly_progress_header_motion_host')),
            matching: find.byType(FitTrackEntranceItem),
          ),
          findsNothing,
        );
        expect(
          find.byKey(const Key('weekly_progress_loading')),
          findsOneWidget,
        );

        // Complete Weekly AFTER 1000ms -> resolved body enters smoothly without re-hiding header.
        weeklyGate.complete();
        await tester.pump();
        final weeklyBody = entranceInside(
          find.byKey(const Key('progress_weekly_overview')),
        );
        expect(weeklyBody, findsOneWidget);
        expect(
          find.ancestor(
            of: find.byKey(const Key('weekly_progress_header_motion_host')),
            matching: find.byType(FitTrackEntranceItem),
          ),
          findsNothing,
        );
        expect(opacityOfWrapper(tester, weeklyBody), 0.0);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));
        expect(opacityOfWrapper(tester, weeklyBody), greaterThan(0.0));
        expect(opacityOfWrapper(tester, weeklyBody), lessThan(1.0));
        await tester.pump(const Duration(milliseconds: 300));
        expect(opacityOfWrapper(tester, weeklyBody), 1.0);
        expect(translateYOfWrapper(tester, weeklyBody), 0.0);

        // Scroll Goal Completion into view while Hydration is STILL loading.
        // Nutrition & Steps already resolved -> whole Goal Completion card enters cohesively,
        // while Hydration row displays its loading bar cleanly.
        await _scrollProgressUntil(
          tester,
          find.byKey(const Key('progress_goal_completion')),
          settle: false,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
        expect(
          opacityOfWrapper(
            tester,
            entranceOfCard(find.byKey(const Key('progress_goal_completion'))),
          ),
          1.0,
        );
        expect(
          find.byKey(const Key('goal_completion_source_loading')),
          findsOneWidget,
        );

        // Scroll Workout analysis into view while workoutGate is still pending.
        await _scrollProgressUntil(
          tester,
          find.byKey(const Key('analytics_loading')),
          settle: false,
        );
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.byKey(const Key('analytics_loading')), findsOneWidget);
        expect(
          find.ancestor(
            of: find.byKey(const Key('analytics_loading')),
            matching: find.byType(FitTrackEntranceItem),
          ),
          findsNothing,
        );

        // Complete Workout gate while in viewport -> WorkoutFrequencyChartCard enters cleanly.
        workoutGate.complete();
        await tester.pump();
        final workoutCardEntrance = entranceOfCard(
          find.byType(WorkoutFrequencyChartCard),
        );
        expect(workoutCardEntrance, findsOneWidget);
        expect(opacityOfWrapper(tester, workoutCardEntrance), 0.0);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));
        expect(opacityOfWrapper(tester, workoutCardEntrance), greaterThan(0.0));
        expect(opacityOfWrapper(tester, workoutCardEntrance), lessThan(1.0));
        await tester.pump(const Duration(milliseconds: 300));
        expect(opacityOfWrapper(tester, workoutCardEntrance), 1.0);
        expect(translateYOfWrapper(tester, workoutCardEntrance), 0.0);

        // Reveal HydrationProgressSection while hydrationGate is still pending.
        await _scrollProgressUntil(
          tester,
          find.byKey(const Key('progress_hydration_loading')),
          settle: false,
        );
        await tester.pump(const Duration(milliseconds: 200));
        expect(
          find.byKey(const Key('progress_hydration_loading')),
          findsOneWidget,
        );
        expect(
          find.ancestor(
            of: find.byKey(const Key('progress_hydration_loading')),
            matching: find.byType(FitTrackEntranceItem),
          ),
          findsNothing,
        );

        // Complete Hydration gate while HydrationProgressSection is in viewport.
        hydrationGate.complete();
        await tester.pump();
        final hydrationBody = entranceInside(
          find.byKey(const Key('progress_hydration_section')),
        );
        expect(hydrationBody, findsOneWidget);
        expect(
          find.ancestor(
            of: find.byKey(const Key('progress_hydration_section')),
            matching: find.byType(FitTrackEntranceItem),
          ),
          findsNothing,
          reason:
              'Hydration outer card header stays steady when loaded onscreen.',
        );
        expect(opacityOfWrapper(tester, hydrationBody), 0.0);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));
        expect(opacityOfWrapper(tester, hydrationBody), greaterThan(0.0));
        expect(opacityOfWrapper(tester, hydrationBody), lessThan(1.0));
        await tester.pump(const Duration(milliseconds: 300));
        expect(opacityOfWrapper(tester, hydrationBody), 1.0);
        expect(translateYOfWrapper(tester, hydrationBody), 0.0);

        // Scroll back to Goal Completion: late Hydration group inside it settles to 1.0 cleanly.
        await _scrollProgressUntil(
          tester,
          find.byKey(const Key('progress_goal_completion')),
          settle: false,
        );
        await tester.pump(const Duration(milliseconds: 400));
        expect(
          find.byKey(const Key('goal_completion_source_loading')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '4. async section resolving before viewport reveal stays unstarted until scrolled into view',
      (tester) async {
        final weightGate = Completer<void>();
        final photoGate = Completer<void>();

        await pumpFullProgressPage(
          tester,
          weightGate: weightGate,
          photoGate: photoGate,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 1000));

        // Resolve async below-the-fold sections while still scrolled at top.
        weightGate.complete();
        photoGate.complete();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));

        final weightCardEntrance = entranceOfCard(
          find.byKey(const Key('progress_weight_snapshot')),
        );
        final photoCardEntrance = entranceOfCard(
          find.byKey(const Key('progress_photo_section')),
        );
        expect(weightCardEntrance, findsOneWidget);
        expect(photoCardEntrance, findsOneWidget);
        expect(opacityOfWrapper(tester, weightCardEntrance), 0.0);
        expect(translateYOfWrapper(tester, weightCardEntrance), 10.0);
        expect(opacityOfWrapper(tester, photoCardEntrance), 0.0);
        expect(translateYOfWrapper(tester, photoCardEntrance), 10.0);

        // Scrolling each into view triggers its full cohesive card entrance.
        await _scrollProgressUntil(
          tester,
          find.byKey(const Key('progress_weight_snapshot')),
          settle: false,
        );
        expect(opacityOfWrapper(tester, weightCardEntrance), 0.0);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));
        expect(opacityOfWrapper(tester, weightCardEntrance), greaterThan(0.0));
        expect(opacityOfWrapper(tester, weightCardEntrance), lessThan(1.0));
        await tester.pump(const Duration(milliseconds: 300));
        expect(opacityOfWrapper(tester, weightCardEntrance), 1.0);

        await _scrollProgressUntil(
          tester,
          find.byKey(const Key('progress_photo_section')),
          settle: false,
        );
        expect(opacityOfWrapper(tester, photoCardEntrance), 0.0);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));
        expect(opacityOfWrapper(tester, photoCardEntrance), greaterThan(0.0));
        expect(opacityOfWrapper(tester, photoCardEntrance), lessThan(1.0));
        await tester.pump(const Duration(milliseconds: 300));
        expect(opacityOfWrapper(tester, photoCardEntrance), 1.0);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '5-6. settled sections never replay when scrolling up/down, changing range/filter, switching tabs, or refreshing',
      (tester) async {
        const pageKey = ValueKey('non_replay_progress');
        final events = StreamController<AuthSession>.broadcast();
        addTearDown(events.close);
        final auth = _ProgressAuthRepository(
          events.stream,
          initialUserId: owner,
        );
        final sessionController = AuthSessionController(auth);
        await sessionController.start();
        addTearDown(sessionController.dispose);

        await pumpFullProgressPage(
          tester,
          pageKey: pageKey,
          auth: auth,
          sessionController: sessionController,
          visible: true,
          refreshVersion: 0,
        );
        await _pumpSettleSafe(tester);

        // Reveal Goal Completion and Activity History and settle both before non-replay checks.
        final goalCard = find.byKey(const Key('progress_goal_completion'));
        await _scrollProgressUntil(tester, goalCard, settle: false);
        await _pumpSettleSafe(tester);
        expect(opacityOfWrapper(tester, entranceOfCard(goalCard)), 1.0);
        final historyCard = find.byKey(
          const Key('progress_activity_history_section'),
        );
        await _scrollProgressUntil(tester, historyCard, settle: false);
        await _pumpSettleSafe(tester);
        expect(opacityOfWrapper(tester, entranceOfCard(historyCard)), 1.0);

        // 5. Scroll back to top and back down -> no replay anywhere.
        await _scrollProgressUntil(
          tester,
          find.byKey(const Key('progress_weekly_overview')),
          settle: false,
        );
        await tester.pump(const Duration(milliseconds: 50));
        expect(
          opacityOfWrapper(
            tester,
            entranceInside(find.byKey(const Key('progress_weekly_overview'))),
          ),
          1.0,
        );
        await _scrollProgressUntil(tester, historyCard, settle: false);
        await tester.pump(const Duration(milliseconds: 50));
        expect(opacityOfWrapper(tester, entranceOfCard(historyCard)), 1.0);

        // 6a. Tap ActivityHistory category filter chip -> no replay.
        await tester.tap(
          find
              .descendant(of: historyCard, matching: find.byType(ChoiceChip))
              .at(1),
        );
        await tester.pump();
        expect(opacityOfWrapper(tester, entranceOfCard(historyCard)), 1.0);
        await tester.pump(const Duration(milliseconds: 150));
        expect(opacityOfWrapper(tester, entranceOfCard(historyCard)), 1.0);

        // 6b. Switch long-term range selector -> settled sections do not replay.
        await _scrollProgressUntil(
          tester,
          find.byKey(const Key('progress_long_term_range_selector')),
          settle: false,
        );
        await tester.pump();
        await tester.tap(
          find.descendant(
            of: find.byKey(const Key('progress_long_term_range_selector')),
            matching: find.text('7 days'),
          ),
        );
        await tester.pump();
        expect(opacityOfWrapper(tester, entranceOfCard(goalCard)), 1.0);
        await tester.pump(const Duration(milliseconds: 120));
        expect(opacityOfWrapper(tester, entranceOfCard(goalCard)), 1.0);

        // 6c. Hide tab and re-show with incremented refreshVersion -> no replay.
        await pumpFullProgressPage(
          tester,
          pageKey: pageKey,
          auth: auth,
          sessionController: sessionController,
          visible: false,
          refreshVersion: 0,
        );
        await tester.pump();
        await pumpFullProgressPage(
          tester,
          pageKey: pageKey,
          auth: auth,
          sessionController: sessionController,
          visible: true,
          refreshVersion: 1,
        );
        await tester.pump();
        expect(
          opacityOfWrapper(
            tester,
            entranceInside(find.byKey(const Key('progress_weekly_overview'))),
          ),
          1.0,
        );
        expect(opacityOfWrapper(tester, entranceOfCard(goalCard)), 1.0);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '7. reduced motion and MediaQuery.disableAnimations bypass entrance transitions initially and on scroll',
      (tester) async {
        for (final useDisableAnimations in [false, true]) {
          await pumpFullProgressPage(
            tester,
            pageKey: ValueKey('reduced_$useDisableAnimations'),
            reducedMotion: useDisableAnimations ? null : true,
            disableAnimations: useDisableAnimations,
          );
          await tester.pump();

          expect(
            find.descendant(
              of: find.byType(FitTrackViewportEntranceHost),
              matching: find.byType(FadeTransition),
            ),
            findsNothing,
          );

          await _scrollProgressUntil(
            tester,
            find.byKey(const Key('progress_photo_section')),
            settle: false,
          );
          expect(
            find.descendant(
              of: find.byType(FitTrackViewportEntranceHost),
              matching: find.byType(FadeTransition),
            ),
            findsNothing,
          );
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      '8. initial offscreen tab deferral prevents playback until revealed while keeping lower sections scroll-deferred',
      (tester) async {
        const pageKey = ValueKey('deferred_tab_progress');
        final events = StreamController<AuthSession>.broadcast();
        addTearDown(events.close);
        final auth = _ProgressAuthRepository(
          events.stream,
          initialUserId: owner,
        );
        final sessionController = AuthSessionController(auth);
        await sessionController.start();
        addTearDown(sessionController.dispose);

        await pumpFullProgressPage(
          tester,
          pageKey: pageKey,
          auth: auth,
          sessionController: sessionController,
          visible: false,
          wrapInTickerMode: true,
        );
        await _pumpSettleSafe(tester);
        await tester.pump(const Duration(milliseconds: 800));

        final weeklyEntrance = entranceInside(
          find.byKey(const Key('progress_weekly_overview')),
        );
        final weightEntrance = entranceOfCard(
          find.byKey(const Key('progress_weight_snapshot')),
        );
        expect(opacityOfWrapper(tester, weeklyEntrance), 0.0);
        expect(opacityOfWrapper(tester, weightEntrance), 0.0);

        // Switching to the Progress tab starts initially visible Weekly only; below-fold Weight waits.
        await pumpFullProgressPage(
          tester,
          pageKey: pageKey,
          auth: auth,
          sessionController: sessionController,
          visible: true,
          wrapInTickerMode: true,
        );
        await tester.pump();
        expect(opacityOfWrapper(tester, weeklyEntrance), 0.0);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));
        expect(opacityOfWrapper(tester, weeklyEntrance), greaterThan(0.0));
        expect(opacityOfWrapper(tester, weeklyEntrance), lessThan(1.0));
        await tester.pump(const Duration(milliseconds: 700));
        expect(opacityOfWrapper(tester, weeklyEntrance), 1.0);
        expect(opacityOfWrapper(tester, weightEntrance), 0.0);

        await _scrollProgressUntil(
          tester,
          find.byKey(const Key('progress_weight_snapshot')),
          settle: false,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));
        expect(opacityOfWrapper(tester, weightEntrance), greaterThan(0.0));
        await _pumpSettleSafe(tester);
        expect(opacityOfWrapper(tester, weightEntrance), 1.0);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '9. jump-to-section navigation reveals target section cleanly without stuck opacity or glitches',
      (tester) async {
        tester.view.physicalSize = const Size(412, 840);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await pumpFullProgressPage(tester);
        await _pumpSettleSafe(tester);

        final photoCard = find.byKey(const Key('progress_photo_section'));
        expect(opacityOfWrapper(tester, entranceOfCard(photoCard)), 0.0);

        await _jumpToProgressSection(tester, 'Photos');
        // Advance both the 260ms programmatic scroll and the deferred 350ms
        // viewport entrance across discrete frames so neither ticker is
        // stranded on its initial anchor frame.
        for (var frame = 0; frame < 20; frame++) {
          await tester.pump(const Duration(milliseconds: 50));
        }

        expect(opacityOfWrapper(tester, entranceOfCard(photoCard)), 1.0);
        expect(translateYOfWrapper(tester, entranceOfCard(photoCard)), 0.0);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '10. clean disposal while sections are waiting offscreen, in stagger delay, pending async load, or mid-entrance leaves no active timers or exceptions, and 320px/2.0x compact layouts stay overflow-free',
      (tester) async {
        final workoutGate = Completer<void>();
        final hydrationGate = Completer<void>();
        await pumpFullProgressPage(
          tester,
          workoutGate: workoutGate,
          hydrationGate: hydrationGate,
        );
        await tester.pump();
        // Start mid-entrance animation on top section while others remain offscreen/pending.
        await tester.pump(const Duration(milliseconds: 40));

        await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
        workoutGate.complete();
        hydrationGate.complete();
        await _pumpSettleSafe(tester);
        expect(tester.takeException(), isNull);

        // 320px width + 2.0x textScale across light and dark themes stays overflow-free during & after entrance.
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(320, 640);
        for (final theme in [AppTheme.light, AppTheme.dark]) {
          await pumpFullProgressPage(
            tester,
            pageKey: ValueKey('compact_progress_${theme.brightness.name}'),
            theme: theme,
            textScale: 2.0,
          );
          await tester.pump();
          expect(tester.takeException(), isNull);
          await tester.pump(const Duration(milliseconds: 350));
          expect(tester.takeException(), isNull);
          await _scrollProgressUntil(
            tester,
            find.byKey(const Key('progress_nutrition_section')),
          );
          expect(tester.takeException(), isNull);
        }

        await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
        await _pumpSettleSafe(tester);
        expect(tester.takeException(), isNull);
      },
    );
  });
}

ProgressPhoto _progressTestPhoto(String id, String ownerId, DateTime date) =>
    ProgressPhoto(
      id: id,
      ownerUserId: ownerId,
      storageObjectPath: '$ownerId/$id.jpg',
      captureDate: date,
      createdAt: DateTime.utc(date.year, date.month, date.day, 12),
      updatedAt: DateTime.utc(date.year, date.month, date.day, 12),
      mimeType: 'image/jpeg',
      fileSizeBytes: 300,
      imageWidth: 800,
      imageHeight: 600,
      note: null,
    );

class _ProgressTestPhotoMetadata implements ProgressPhotoRepository {
  _ProgressTestPhotoMetadata(this.photos);

  final List<ProgressPhoto> photos;
  int pageCalls = 0;
  String? Function() ownerId = () => owner;
  Completer<void>? pageGate;

  @override
  Future<ProgressPhotoResult<ProgressPhotoPage>> page(
    ProgressPhotoFilter filter,
  ) async {
    pageCalls++;
    if (pageGate != null) {
      await pageGate!.future;
    }
    final rows =
        photos.where((photo) => photo.ownerUserId == ownerId()).toList()
          ..sort((a, b) {
            final date = b.captureDate.compareTo(a.captureDate);
            return date != 0 ? date : b.id.compareTo(a.id);
          });
    final filtered = rows.take(filter.limit).toList();
    return ProgressPhotoSuccess(
      ProgressPhotoPage(
        photos: filtered,
        hasMore: false,
        nextDate: null,
        nextId: null,
      ),
    );
  }

  @override
  Future<ProgressPhotoResult<ProgressPhoto?>> get(String id) async =>
      ProgressPhotoSuccess(
        photos
            .where((photo) => photo.id == id && photo.ownerUserId == ownerId())
            .firstOrNull,
      );

  @override
  Future<ProgressPhotoResult<ProgressPhoto>> create(
    ProgressPhotoDraft draft,
  ) async => const ProgressPhotoFailure(ProgressPhotoFailureKind.unavailable);

  @override
  Future<ProgressPhotoResult<ProgressPhoto>> update(
    String id,
    ProgressPhotoUpdate update, {
    required DateTime expectedUpdatedAt,
  }) async => const ProgressPhotoFailure(ProgressPhotoFailureKind.unavailable);

  @override
  Future<ProgressPhotoResult<void>> delete(
    String id, {
    required DateTime expectedUpdatedAt,
  }) async {
    photos.removeWhere((photo) => photo.id == id);
    return const ProgressPhotoSuccess(null);
  }
}

class _ProgressTestPhotoStorage implements ProgressPhotoStorageRepository {
  int urlCalls = 0;
  String nextUrl = 'https://private.invalid/progress-photo';

  @override
  Future<ProgressPhotoStorageResult<String>> signedViewUrl(
    ProgressPhoto photo, {
    Duration lifetime = const Duration(minutes: 10),
  }) async {
    urlCalls++;
    return ProgressPhotoStorageSuccess(nextUrl);
  }

  @override
  Future<ProgressPhotoStorageResult<void>> upload(
    ProgressPhoto photo,
    Uint8List bytes,
  ) async => const ProgressPhotoStorageSuccess(null);

  @override
  Future<ProgressPhotoStorageResult<void>> delete(ProgressPhoto photo) async =>
      const ProgressPhotoStorageSuccess(null);
}

class _GoalTestWeightRecords implements WeightRecordRepository {
  _GoalTestWeightRecords({
    required this.records,
    this.failRangedHistory = false,
    this.failAllHistory = false,
  });

  final List<WeightRecord> records;
  final bool failRangedHistory;
  bool failAllHistory;
  Completer<void>? gate;

  @override
  Future<WeightResult<List<WeightRecord>>> listHistory({
    DateTime? from,
    DateTime? through,
    DateTime? beforeDate,
    String? beforeId,
    int limit = 30,
  }) async {
    if (gate != null) {
      await gate!.future;
    }
    final isAllHistory = from == null || from == DateTime.utc(1);
    if (isAllHistory && failAllHistory) {
      return const WeightFailure(WeightFailureKind.unavailable);
    }
    final isRanged = from != null && from != DateTime.utc(1);
    if (isRanged && failRangedHistory) {
      return const WeightFailure(WeightFailureKind.unavailable);
    }
    final filtered =
        records.where((record) {
          if (from != null && record.measuredOn.isBefore(from)) return false;
          if (through != null && record.measuredOn.isAfter(through)) {
            return false;
          }
          if (beforeDate != null) {
            final dateComparison = record.measuredOn.compareTo(beforeDate);
            if (dateComparison > 0) return false;
            if (dateComparison == 0 &&
                beforeId != null &&
                record.id.compareTo(beforeId) >= 0) {
              return false;
            }
          }
          return true;
        }).toList()..sort((a, b) {
          final date = b.measuredOn.compareTo(a.measuredOn);
          return date != 0 ? date : b.id.compareTo(a.id);
        });
    return WeightSuccess(filtered.take(limit).toList());
  }

  @override
  Future<WeightResult<WeightRecord?>> getLatest() async {
    if (gate != null) {
      await gate!.future;
    }
    if (records.isEmpty) return const WeightSuccess(null);
    final sorted = records.toList()
      ..sort((a, b) {
        final date = b.measuredOn.compareTo(a.measuredOn);
        return date != 0 ? date : b.id.compareTo(a.id);
      });
    return WeightSuccess(sorted.first);
  }

  @override
  Future<WeightResult<WeightRecord>> create(WeightRecordDraft draft) async =>
      const WeightFailure(WeightFailureKind.unexpected);

  @override
  Future<WeightResult<void>> delete(
    String id, {
    required DateTime expectedUpdatedAt,
  }) async => const WeightFailure(WeightFailureKind.unexpected);

  @override
  Future<WeightResult<WeightRecord?>> get(String id) async =>
      const WeightFailure(WeightFailureKind.unexpected);

  @override
  Future<WeightResult<WeightRecord>> update(
    String id,
    WeightRecordDraft draft, {
    required DateTime expectedUpdatedAt,
  }) async => const WeightFailure(WeightFailureKind.unexpected);
}

class _GoalTestWeightGoals implements WeightGoalRepository {
  _GoalTestWeightGoals(this.goal);

  final WeightGoal? goal;

  @override
  Future<WeightResult<WeightGoal?>> getCurrent() async => WeightSuccess(goal);

  @override
  Future<WeightResult<WeightGoal>> create(WeightGoalDraft draft) async =>
      const WeightFailure(WeightFailureKind.unexpected);

  @override
  Future<WeightResult<WeightGoal>> update(
    String id,
    WeightGoalDraft draft, {
    required DateTime expectedUpdatedAt,
  }) async => const WeightFailure(WeightFailureKind.unexpected);
}

class _ActivityTemplates implements WorkoutTemplateRepository {
  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ActivityWorkouts
    implements
        WorkoutSessionRepository,
        WorkoutHistoryRepository,
        WorkoutAnalyticsRepository {
  _ActivityWorkouts(this.records);
  final List<WorkoutAnalyticsRecord> records;
  int analyticsCalls = 0;
  int historyCalls = 0;

  @override
  Future<WorkoutResult<WorkoutAnalyticsData>> analytics({
    DateTime? from,
    DateTime? through,
  }) async {
    analyticsCalls++;
    return WorkoutSuccess(WorkoutAnalyticsData(records: records));
  }

  @override
  Future<WorkoutResult<List<WorkoutSession>>> history({
    WorkoutSessionStatus? status,
    DateTime? from,
    DateTime? through,
    WorkoutSession? before,
    int limit = 20,
  }) async {
    historyCalls++;
    final sessions =
        <String, WorkoutSession>{
            for (final record in records) record.session.id: record.session,
          }.values.where((item) {
            if (status != null && item.status != status) return false;
            if (from != null && item.startedAt.isBefore(from)) return false;
            if (through != null && item.startedAt.isAfter(through)) {
              return false;
            }
            if (before == null) return true;
            final time = item.startedAt.compareTo(before.startedAt);
            return time < 0 || (time == 0 && item.id.compareTo(before.id) < 0);
          }).toList()
          ..sort((a, b) {
            final time = b.startedAt.compareTo(a.startedAt);
            return time != 0 ? time : b.id.compareTo(a.id);
          });
    return WorkoutSuccess(sessions.take(limit).toList());
  }

  @override
  Future<WorkoutResult<WorkoutSession?>> getSession(String id) async {
    for (final record in records) {
      if (record.session.id == id) return WorkoutSuccess(record.session);
    }
    return const WorkoutSuccess(null);
  }

  @override
  Future<WorkoutResult<List<WorkoutSessionExercise>>> sessionExercises(
    String id,
  ) async => WorkoutSuccess(
    records
        .where((record) => record.session.id == id)
        .map((record) => record.exercise)
        .whereType<WorkoutSessionExercise>()
        .toList(),
  );

  @override
  Future<WorkoutResult<List<WorkoutPreviousPerformance>>> previousPerformance(
    String id,
  ) async => const WorkoutSuccess([]);

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ActivitySets implements WorkoutSetRepository {
  _ActivitySets(this.values);
  final Map<String, List<WorkoutSet>> values;

  @override
  Future<WorkoutResult<List<WorkoutSet>>> listSets(
    String sessionExerciseId,
  ) async => WorkoutSuccess(values[sessionExerciseId] ?? const []);

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ActivityMeals implements MealRepository {
  _ActivityMeals(this.currentUserId, this.rows);
  @override
  final String? currentUserId;
  final List<MealEntry> rows;

  @override
  Future<MealRepositoryResult<List<MealEntry>>> listHistory({
    required DateTime from,
    required DateTime through,
    MealType? mealType,
    MealEntry? before,
    int limit = 30,
  }) async => MealRepositorySuccess(
    before == null ? rows.take(limit).toList() : const [],
  );

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _GatedHydrationEntryRepository implements HydrationEntryRepository {
  _GatedHydrationEntryRepository(this._inner, this._gate);

  final HydrationEntryRepository _inner;
  final Completer<void> _gate;

  @override
  Future<HydrationResult<HydrationEntry>> create(HydrationEntryDraft draft) =>
      _inner.create(draft);

  @override
  Future<HydrationResult<HydrationEntry>> update(
    String id,
    HydrationEntryDraft draft, {
    required DateTime expectedUpdatedAt,
  }) => _inner.update(id, draft, expectedUpdatedAt: expectedUpdatedAt);

  @override
  Future<HydrationResult<void>> delete(
    String id, {
    required DateTime expectedUpdatedAt,
  }) => _inner.delete(id, expectedUpdatedAt: expectedUpdatedAt);

  @override
  Future<HydrationResult<List<HydrationEntry>>> getForDate(DateTime date) =>
      _inner.getForDate(date);

  @override
  Future<HydrationResult<List<HydrationEntry>>> listHistory({
    DateTime? from,
    DateTime? through,
    DateTime? beforeDate,
    String? beforeId,
    int limit = 30,
  }) async {
    await _gate.future;
    return _inner.listHistory(
      from: from,
      through: through,
      beforeDate: beforeDate,
      beforeId: beforeId,
      limit: limit,
    );
  }

  @override
  Future<HydrationResult<int>> totalForDate(DateTime date) =>
      _inner.totalForDate(date);
}

class _ThrowingStepsRepository implements DailyStepsRepository {
  @override
  Future<DailyStepsResult<StepGoal?>> getGoal() =>
      Future.error(StateError('steps goal failure'));

  @override
  Future<DailyStepsResult<List<DailyStepRecord>>> list({
    required DateTime from,
    required DateTime through,
    DateTime? beforeDate,
    int limit = 30,
  }) => Future.error(StateError('steps list failure'));

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ThrowingHydrationEntryRepository implements HydrationEntryRepository {
  @override
  Future<HydrationResult<List<HydrationEntry>>> listHistory({
    DateTime? from,
    DateTime? through,
    DateTime? beforeDate,
    String? beforeId,
    int limit = 30,
  }) => Future.error(StateError('hydration history failure'));

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ThrowingHydrationGoalRepository implements HydrationGoalRepository {
  @override
  Future<HydrationResult<HydrationGoal?>> getCurrent() =>
      Future.error(StateError('hydration goal failure'));

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _scrollProgressUntil(
  WidgetTester tester,
  Finder target, {
  bool settle = true,
}) async {
  final elements = target.evaluate();
  if (elements.isEmpty) {
    throw TestFailure('Could not find $target inside progress_analytics_list.');
  }
  final targetElement = elements.first;
  final targetObject = targetElement.renderObject;
  if (targetObject == null) {
    throw TestFailure(
      'Target $target does not have an attached RenderObject to reveal.',
    );
  }
  var revealObject = targetObject;
  var scrolled = false;
  targetElement.visitAncestorElements((ancestor) {
    if (ancestor is StatefulElement && ancestor.state is ScrollableState) {
      final scrollableState = ancestor.state as ScrollableState;
      scrollableState.position.ensureVisible(revealObject, alignment: 0.5);
      final scrollableObject = ancestor.renderObject;
      if (scrollableObject != null) {
        revealObject = scrollableObject;
      }
      scrolled = true;
    }
    return true;
  });
  if (!scrolled) {
    throw TestFailure('Target $target is not inside any Scrollable ancestor.');
  }
  if (settle) {
    await _pumpSettleSafe(tester);
  } else {
    await tester.pump();
  }
}

Future<void> _revealProgressNavigation(WidgetTester tester) async {
  final jumpButton = find.byKey(const Key('progress_jump_to_section'));
  if (jumpButton.evaluate().isNotEmpty) return;
  final listFinder = find.byKey(const Key('progress_analytics_list'));
  final scrollable = tester.state<ScrollableState>(
    find.descendant(of: listFinder, matching: find.byType(Scrollable)).first,
  );
  if (scrollable.position.pixels <= 160) {
    await tester.drag(listFinder, const Offset(0, -320));
    await _pumpSettleSafe(tester);
  }
  await tester.drag(listFinder, const Offset(0, 100));
  await _pumpSettleSafe(tester);
}

Future<void> _jumpToProgressSection(WidgetTester tester, String label) async {
  await _revealProgressNavigation(tester);
  final jumpButton = find.byKey(const Key('progress_jump_to_section'));
  await tester.tap(jumpButton);
  await _pumpSettleSafe(tester);
  final itemFinder = find.byKey(
    Key('progress_jump_${label.toLowerCase().replaceAll(' ', '_')}'),
  );
  await tester.ensureVisible(itemFinder);
  await _pumpSettleSafe(tester);
  await tester.tap(itemFinder);
  await _pumpSettleSafe(tester);
}

CardioAnalytics _summary(int count) => CardioAnalytics(
  activityCount: count,
  durationSeconds: count * 60,
  distance: const CardioMetricTotal(value: 0, recordedCount: 0),
  calories: const CardioMetricTotal(value: 0, recordedCount: 0),
  byType: [
    CardioActivityTypeAnalytics(
      activityType: CardioActivityType.running,
      activityCount: count,
      durationSeconds: count * 60,
      distance: const CardioMetricTotal(value: 0, recordedCount: 0),
      calories: const CardioMetricTotal(value: 0, recordedCount: 0),
    ),
  ],
);

CardioActivity _cardio(
  String id,
  CardioActivityType type, {
  String ownerUserId = cardioTestOwner,
  DateTime? date,
  int durationSeconds = 600,
  double? distance,
  int? calories,
}) => CardioActivity(
  id: id,
  ownerUserId: ownerUserId,
  activityType: type,
  activityAt: date ?? DateTime.utc(2026, 12, 7, 10),
  durationSeconds: durationSeconds,
  distanceKm: distance,
  caloriesBurnedKcal: calories,
  createdAt: DateTime.utc(2026, 12, 7, 11),
  updatedAt: DateTime.utc(2026, 12, 7, 11),
);

Widget _reducedMotionApp(Widget app) => FitTrackMotionScope(
  config: const FitTrackMotionConfig(reducedMotion: true),
  child: app,
);

Future<void> _pumpSettleSafe(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 800));
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump();
}

class _GoalCompletionMealRepository implements MealRepository {
  _GoalCompletionMealRepository({
    required this.ownerProvider,
    required this.entries,
  });

  final String? Function() ownerProvider;
  final List<MealEntry> entries;
  int listCalls = 0;
  final requestedRanges = <(DateTime, DateTime)>[];
  Completer<void>? gate;

  @override
  String? get currentUserId => ownerProvider();

  @override
  Future<MealRepositoryResult<List<MealEntry>>> listHistory({
    required DateTime from,
    required DateTime through,
    MealType? mealType,
    MealEntry? before,
    int limit = 30,
  }) async {
    listCalls++;
    requestedRanges.add((from, through));
    if (gate != null) {
      await gate!.future;
    }
    final activeOwner = currentUserId;
    if (activeOwner == null) {
      return const MealRepositoryFailure(
        MealRepositoryFailureKind.unauthenticated,
      );
    }
    final rows = entries
        .where(
          (entry) =>
              entry.ownerUserId == activeOwner &&
              !entry.calendarDate.isBefore(from) &&
              !entry.calendarDate.isAfter(through) &&
              before == null,
        )
        .take(limit)
        .toList();
    return MealRepositorySuccess(rows);
  }

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _GoalCompletionNutritionGoalsRepository
    implements NutritionGoalsRepository {
  _GoalCompletionNutritionGoalsRepository({
    required this.ownerProvider,
    required this.goalsByOwner,
  });

  final String? Function() ownerProvider;
  final Map<String, NutritionGoals> goalsByOwner;

  @override
  String? get currentUserId => ownerProvider();

  @override
  Future<NutritionGoalsResult<NutritionGoals?>> loadCurrent() async {
    final activeOwner = currentUserId;
    if (activeOwner == null) {
      return const NutritionGoalsFailure(
        NutritionGoalsFailureKind.unauthenticated,
      );
    }
    return NutritionGoalsSuccess(goalsByOwner[activeOwner]);
  }

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _GoalTestProfileRepo implements ProfileRepository {
  _GoalTestProfileRepo(this.currentUserId);

  @override
  final String? currentUserId;

  @override
  Future<ProfileDataResult<PersonalProfile?>> loadCurrentProfile() async =>
      const ProfileDataSuccess(null);

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _GoalTestFitnessProfileRepo implements FitnessProfileRepository {
  _GoalTestFitnessProfileRepo(this.currentUserId, this.profile);

  @override
  final String? currentUserId;
  final FitnessProfile? profile;

  @override
  Future<ProfileDataResult<FitnessProfile?>>
  loadCurrentFitnessProfile() async => ProfileDataSuccess(profile);

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _GoalTestFitnessTargetsRepo implements FitnessTargetsRepository {
  _GoalTestFitnessTargetsRepo(this.currentUserId);

  @override
  final String? currentUserId;

  @override
  Future<ProfileDataResult<FitnessTargets?>>
  loadCurrentFitnessTargets() async => const ProfileDataSuccess(null);

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
