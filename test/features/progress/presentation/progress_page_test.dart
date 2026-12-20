import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/features/auth/domain/auth_repository.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/auth/domain/registration.dart';
import 'package:fittrack/features/auth/presentation/auth_repository_scope.dart';
import 'package:fittrack/features/home/domain/home_dashboard_repository.dart';
import 'package:fittrack/features/progress/domain/weekly_progress_analytics.dart';
import 'package:fittrack/features/progress/presentation/progress_page.dart';
import 'package:fittrack/features/cardio/domain/cardio_activity.dart';
import 'package:fittrack/features/cardio/domain/cardio_activity_repository.dart';
import 'package:fittrack/features/cardio/domain/cardio_analytics.dart';
import 'package:fittrack/features/cardio/presentation/cardio_activity_details_page.dart';
import 'package:fittrack/features/cardio/presentation/cardio_section_page.dart';
import 'package:fittrack/features/cardio/presentation/cardio_repository_scope.dart';
import 'package:fittrack/features/hydration/domain/hydration_entry.dart';
import 'package:fittrack/features/hydration/domain/hydration_goal.dart';
import 'package:fittrack/features/hydration/presentation/hydration_repository_scope.dart';

import '../../hydration/support/fake_hydration_repository.dart';

import '../../cardio/support/fake_cardio_activity_repository.dart';

import 'package:fittrack/features/workouts/data/exercise_repository.dart';
import 'package:fittrack/features/workouts/domain/exercise.dart';
import 'package:fittrack/features/workouts/domain/workout_models.dart';
import 'package:fittrack/features/workouts/domain/workout_repositories.dart';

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
  @override
  Future<WorkoutResult<WorkoutAnalyticsData>> analytics({
    DateTime? from,
    DateTime? through,
  }) async {
    calls++;
    this.from = from;
    this.through = through;
    if (throwOnAnalytics) throw Exception('test repository failure');
    return fail
        ? const WorkoutFailure(WorkoutFailureKind.unavailable)
        : WorkoutSuccess(
            WorkoutAnalyticsData(records: records, isPartial: isPartial),
          );
  }
}

class _ProgressAuthRepository implements AuthRepository {
  _ProgressAuthRepository(this.events);
  final Stream<AuthSession> events;
  @override
  Stream<AuthSession> get authStateChanges => events;
  @override
  Future<AuthSession> restoreSession() async => const AuthSession(
    AuthSessionStatus.authenticated,
    userId: 'progress-user',
  );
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
      const MaterialApp(home: Scaffold(body: ProgressPage())),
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
      MaterialApp(
        home: Scaffold(
          body: HydrationRepositoryScope(
            entries: hydration.entryRepository,
            goals: hydration.goalRepository,
            child: ProgressPage(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(hydration.historyCalls, 2);
    await _jumpToProgressSection(tester, 'Daily activity');
    expect(find.byKey(const Key('progress_hydration_partial')), findsOneWidget);
    expect(find.textContaining('Total 1000 ml'), findsOneWidget);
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
        MaterialApp(
          home: Scaffold(
            body: HydrationRepositoryScope(
              entries: hydration.entryRepository,
              goals: hydration.goalRepository,
              child: ProgressPage(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _jumpToProgressSection(tester, 'Daily activity');
      expect(find.text('Hydration progress'), findsOneWidget);
      expect(find.textContaining('Total 650 ml'), findsOneWidget);
      expect(find.textContaining('1 goal-achieved days'), findsOneWidget);
      expect(find.textContaining('Current configured goal:'), findsOneWidget);
      expect(find.text('Below current goal'), findsOneWidget);
      expect(find.text('Current goal met'), findsOneWidget);
      expect(
        find.byKey(Key('progress_hydration_day_$todayKey')),
        findsOneWidget,
      );
    },
  );

  final exercises = const LocalExerciseRepository();
  final exercise = exercises.getAllBuiltInExercises().first;

  testWidgets(
    'renders real metrics, frequency, category and selected exercise performance',
    (tester) async {
      final repository = _Analytics([_record(exercise)]);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ProgressPage(repository: repository, exercises: exercises),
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
      expect(find.text('Average recorded duration'), findsOneWidget);
      expect(find.text('Active workout days'), findsOneWidget);
      for (
        var i = 0;
        i < 8 &&
            find
                .byKey(const Key('analytics_exercise_selector'))
                .evaluate()
                .isEmpty;
        i++
      ) {
        await tester.drag(
          find.byKey(const Key('progress_analytics_list')),
          const Offset(0, -500),
        );
        await tester.pumpAndSettle();
      }
      expect(
        find.byKey(const Key('analytics_exercise_selector')),
        findsOneWidget,
      );
      final selector = tester.widget<DropdownMenu<String>>(
        find.byKey(const Key('analytics_exercise_selector')),
      );
      expect(selector.enableFilter, isTrue);
      await tester.pumpAndSettle();
      expect(find.text(exercise.name), findsWidgets);
      expect(find.textContaining('Estimated 1RM · Epley:'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('trend in .* with')), findsWidgets);
      final pointLabels = tester
          .widgetList<Semantics>(find.byType(Semantics))
          .map((semantics) => semantics.properties.label)
          .whereType<String>()
          .toList();
      expect(
        pointLabels.any(
          (label) =>
              label.contains('December 1, 2026') && label.contains('kg × reps'),
        ),
        isTrue,
      );
      expect(
        find.text('Completed weighted-set volume · kg × reps'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('partial workout pages are labeled in Progress', (tester) async {
    final repository = _Analytics([_record(exercise)])..isPartial = true;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProgressPage(repository: repository, exercises: exercises),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _jumpToProgressSection(tester, 'Workouts');
    expect(find.byKey(const Key('progress_workout_partial')), findsOneWidget);
  });

  testWidgets(
    'selected date ranges and all history use consistent repository bounds',
    (tester) async {
      final repository = _Analytics([_record(exercise)]);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ProgressPage(repository: repository, exercises: exercises),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(repository.from, isNotNull);
      expect(repository.through, isNotNull);
      await _scrollProgressUntil(
        tester,
        find.byKey(const Key('analytics_range_ninetyDays')),
      );
      await tester.tap(find.byKey(const Key('analytics_range_ninetyDays')));
      await tester.pumpAndSettle();
      expect(repository.through!.difference(repository.from!).inDays, 90);
      await tester.tap(find.byKey(const Key('analytics_range_allHistory')));
      await tester.pumpAndSettle();
      expect(repository.from, isNull);
      expect(repository.through, isNull);
    },
  );

  testWidgets('empty and sanitized error states allow retry', (tester) async {
    tester.view.physicalSize = const Size(800, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repository = _Analytics(const [])..fail = true;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProgressPage(repository: repository, exercises: exercises),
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
      MaterialApp(
        home: Scaffold(
          body: ProgressPage(repository: repository, exercises: exercises),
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
        MaterialApp(
          home: Scaffold(
            body: ProgressPage(
              repository: _Analytics(const []),
              exercises: exercises,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('progress_analytics_list')), findsOneWidget);
      final jumpButton = find.byKey(const Key('progress_jump_to_section'));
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
      final longTermRect = tester.getRect(find.text('Long-term progress'));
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
    'Progress heading exposes semantics, stays clean without intro prose, and pins navigation on scroll',
    (tester) async {
      tester.view.physicalSize = const Size(412, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final semanticsHandle = tester.ensureSemantics();
      try {
        final hydration = FakeHydrationRepository();
        await tester.pumpWidget(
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
        expect(
          find.descendant(
            of: jumpButton,
            matching: find.text('Weekly progress'),
          ),
          findsOneWidget,
        );

        // Conditional destination appears when hydration repository is present.
        await tester.tap(jumpButton);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('progress_jump_daily_activity')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('progress_jump_weekly_progress')));
        await tester.pumpAndSettle();

        // Scroll past the heading and verify pinned navigation stays visible
        // and updates the active section label during manual scrolling.
        await tester.drag(
          find.byKey(const Key('progress_analytics_list')),
          const Offset(0, -1400),
        );
        await tester.pumpAndSettle();
        expect(headingFinder, findsNothing);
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

        // Scroll back to the top and confirm active label resets cleanly.
        await tester.drag(
          find.byKey(const Key('progress_analytics_list')),
          const Offset(0, 4000),
        );
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: jumpButton,
            matching: find.text('Weekly progress'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('progress_analytics_list')),
            matching: find.byType(Scrollable),
          ),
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
    );
    await tester.pumpAndSettle();
    final jumpButton = find.byKey(const Key('progress_jump_to_section'));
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
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: ProgressPage(repository: repository, exercises: exercises),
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
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('progress_analytics_list')), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const Key('progress_nutrition_section')),
        300,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('progress_analytics_list')),
              matching: find.byType(Scrollable),
            )
            .first,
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
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('cardio_progress_heading')),
        400,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('progress_analytics_list')),
              matching: find.byType(Scrollable),
            )
            .first,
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
      expect(find.text('Recorded duration · minutes'), findsOneWidget);
      expect(cardio.listQueries.single.limit, 100);
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(
        find.byKey(
          const Key(
            'progress_recent_cardio_123e4567-e89b-42d3-a456-426614174101',
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(
          const Key(
            'progress_recent_cardio_123e4567-e89b-42d3-a456-426614174101',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(CardioActivityDetailsPage), findsOneWidget);
      expect(find.text('Activity details'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('cardio_progress_heading')), findsOneWidget);
    },
  );

  testWidgets(
    'cardio retry, empty state, range bounds, history, detail and theme render',
    (tester) async {
      final cardio = FakeCardioActivityRepository()
        ..analyticsFailure = CardioFailureKind.unavailable;
      await tester.pumpWidget(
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
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('cardio_progress_error')),
        400,
        scrollable: _progressScrollable(tester),
      );
      expect(find.textContaining('temporarily unavailable'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const Key('retry_cardio_progress')),
        400,
        scrollable: _progressScrollable(tester),
      );
      await tester.ensureVisible(
        find.byKey(const Key('retry_cardio_progress')),
      );
      await tester.pumpAndSettle();
      cardio.analyticsFailure = null;
      await tester.tap(find.byKey(const Key('retry_cardio_progress')));
      await tester.pumpAndSettle();
      expect(find.text('No cardio activities in this range.'), findsOneWidget);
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
      await tester.scrollUntilVisible(
        find.byKey(const Key('open_cardio_history_from_progress')),
        400,
        scrollable: _progressScrollable(tester),
      );
      await tester.ensureVisible(
        find.byKey(const Key('open_cardio_history_from_progress')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const Key('open_cardio_history_from_progress')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(CardioSectionPage), findsOneWidget);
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
    );
    await tester.pump();
    await _scrollProgressUntil(
      tester,
      find.byKey(const Key('analytics_range_ninetyDays')),
    );
    await tester.tap(find.byKey(const Key('analytics_range_ninetyDays')));
    await tester.pump();
    second.complete(CardioSuccess(_summary(2)));
    await tester.pumpAndSettle();
    first.complete(CardioSuccess(_summary(1)));
    await tester.pumpAndSettle();
    await _scrollProgressUntil(tester, find.text('Recorded activities'));
    expect(find.text('2'), findsWidgets);
    expect(cardio.analyticsQueries, hasLength(2));
  });

  testWidgets('Progress week navigation loads previous calendar week', (
    tester,
  ) async {
    final repository = HomeDashboardRepository(currentUserId: () => owner);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProgressPage(
            repository: _Analytics(const []),
            exercises: exercises,
            weeklyRepository: repository,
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
          MaterialApp(
            home: Scaffold(
              body: ProgressPage(
                repository: repository,
                exercises: exercises,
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
          find.text('Explore your fitness trends across different time ranges.'),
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

        // Verify all four range chips meet 48 px minimum height, expose
        // selected state, preserve active section, and ignore no-op re-taps.
        for (final rangeKey in const [
          'analytics_range_sevenDays',
          'analytics_range_thirtyDays',
          'analytics_range_ninetyDays',
          'analytics_range_allHistory',
        ]) {
          final chip = find.byKey(Key(rangeKey));
          await tester.ensureVisible(chip);
          await tester.pumpAndSettle();
          expect(tester.getSize(chip).height, greaterThanOrEqualTo(48));
        }

        final callsBeforeNoOp = repository.calls;
        await tester.tap(find.byKey(const Key('analytics_range_thirtyDays')));
        await tester.pumpAndSettle();
        expect(repository.calls, callsBeforeNoOp);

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
        expect(
          find.descendant(
            of: jumpButton,
            matching: find.text('Long-term progress'),
          ),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const Key('analytics_range_ninetyDays')));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<ChoiceChip>(
                find.byKey(const Key('analytics_range_ninetyDays')),
              )
              .selected,
          isTrue,
        );

        await tester.tap(find.byKey(const Key('analytics_range_allHistory')));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<ChoiceChip>(
                find.byKey(const Key('analytics_range_allHistory')),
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
          find.byKey(const Key('analytics_range_allHistory')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      }
    },
  );
}

Finder _progressScrollable(WidgetTester tester) => find
    .descendant(
      of: find.byKey(const Key('progress_analytics_list')),
      matching: find.byType(Scrollable),
    )
    .first;

Future<void> _scrollProgressUntil(WidgetTester tester, Finder target) async {
  await tester.scrollUntilVisible(
    target,
    300,
    scrollable: _progressScrollable(tester),
  );
}

Future<void> _jumpToProgressSection(WidgetTester tester, String label) async {
  if (find.byKey(const Key('progress_jump_to_section')).evaluate().isEmpty) {
    await tester.drag(
      find.byKey(const Key('progress_analytics_list')),
      const Offset(0, 10000),
    );
    await tester.pumpAndSettle();
  }
  await tester.ensureVisible(find.byKey(const Key('progress_jump_to_section')));
  await tester.tap(find.byKey(const Key('progress_jump_to_section')));
  await tester.pumpAndSettle();
  await tester.tap(
    find.byKey(
      Key('progress_jump_${label.toLowerCase().replaceAll(' ', '_')}'),
    ),
  );
  await tester.pumpAndSettle();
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
  DateTime? date,
  double? distance,
  int? calories,
}) => CardioActivity(
  id: id,
  ownerUserId: cardioTestOwner,
  activityType: type,
  activityAt: date ?? DateTime.utc(2026, 12, 7, 10),
  durationSeconds: 600,
  distanceKm: distance,
  caloriesBurnedKcal: calories,
  createdAt: DateTime.utc(2026, 12, 7, 11),
  updatedAt: DateTime.utc(2026, 12, 7, 11),
);
