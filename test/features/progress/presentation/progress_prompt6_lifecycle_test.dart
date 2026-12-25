import 'dart:async';
import 'dart:typed_data';

import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/auth/domain/auth_repository.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/auth/domain/registration.dart';
import 'package:fittrack/features/auth/presentation/auth_repository_scope.dart';
import 'package:fittrack/features/cardio/domain/cardio_activity.dart';
import 'package:fittrack/features/cardio/domain/cardio_activity_repository.dart';
import 'package:fittrack/features/cardio/domain/cardio_analytics.dart';
import 'package:fittrack/features/cardio/presentation/cardio_repository_scope.dart';
import 'package:fittrack/features/home/domain/home_dashboard_repository.dart';
import 'package:fittrack/features/home/presentation/home_dashboard_repository_scope.dart';
import 'package:fittrack/features/hydration/domain/hydration_entry.dart';
import 'package:fittrack/features/hydration/presentation/hydration_repository_scope.dart';
import 'package:fittrack/features/nutrition/domain/food_repository.dart';
import 'package:fittrack/features/nutrition/domain/meal_entry.dart';
import 'package:fittrack/features/nutrition/domain/meal_repository.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_goals.dart';
import 'package:fittrack/features/nutrition/domain/nutrition_goals_repository.dart';
import 'package:fittrack/features/nutrition/presentation/food_repository_scope.dart';
import 'package:fittrack/features/progress/presentation/progress_page.dart';
import 'package:fittrack/features/progress_photos/domain/progress_photo.dart';
import 'package:fittrack/features/progress_photos/domain/progress_photo_repository.dart';
import 'package:fittrack/features/progress_photos/presentation/progress_photo_repository_scope.dart';
import 'package:fittrack/features/steps/domain/daily_step_record.dart';
import 'package:fittrack/features/steps/presentation/daily_steps_repository_scope.dart';
import 'package:fittrack/features/weight/domain/weight_goal.dart';
import 'package:fittrack/features/weight/domain/weight_record.dart';
import 'package:fittrack/features/weight/domain/weight_repository.dart';
import 'package:fittrack/features/weight/presentation/weight_repository_scope.dart';
import 'package:fittrack/features/workouts/data/exercise_repository.dart';
import 'package:fittrack/features/workouts/domain/exercise.dart';
import 'package:fittrack/features/workouts/domain/workout_analytics.dart';
import 'package:fittrack/features/workouts/domain/workout_models.dart';
import 'package:fittrack/features/workouts/domain/workout_repositories.dart';
import 'package:fittrack/features/workouts/presentation/workout_history_page.dart';
import 'package:fittrack/features/workouts/presentation/workout_repository_scope.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../cardio/support/fake_cardio_activity_repository.dart';
import '../../hydration/support/fake_hydration_repository.dart';
import '../../steps/support/fake_daily_steps_repository.dart';

const _ownerA = '123e4567-e89b-42d3-a456-426614174000';
const _ownerB = '123e4567-e89b-42d3-a456-426614174099';
final _fixedNow = DateTime(2026, 12, 10, 12);
final _fixedToday = DateTime.utc(2026, 12, 10);

Widget _reducedMotionApp(Widget app) => FitTrackMotionScope(
  config: const FitTrackMotionConfig(reducedMotion: true),
  child: app,
);

Future<void> _scrollTo(WidgetTester tester, Finder target) async {
  final elements = target.evaluate();
  if (elements.isEmpty) {
    throw TestFailure('Could not find $target in ProgressPage.');
  }
  final targetElement = elements.first;
  var revealObject = targetElement.renderObject!;
  targetElement.visitAncestorElements((ancestor) {
    if (ancestor is StatefulElement && ancestor.state is ScrollableState) {
      (ancestor.state as ScrollableState).position.ensureVisible(
        revealObject,
        alignment: 0.5,
      );
      if (ancestor.renderObject != null) {
        revealObject = ancestor.renderObject!;
      }
    }
    return true;
  });
  await tester.pumpAndSettle();
}

Future<void> _jumpToSection(WidgetTester tester, String label) async {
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
  final itemFinder = find.byKey(
    Key('progress_jump_${label.toLowerCase().replaceAll(' ', '_')}'),
  );
  await tester.ensureVisible(itemFinder);
  await tester.pumpAndSettle();
  await tester.tap(itemFinder);
  await tester.pumpAndSettle();
}

WorkoutAnalyticsRecord _workoutRecord(
  Exercise exercise, {
  required String sessionId,
  required String ownerId,
  required String name,
  required DateTime date,
  int durationSeconds = 2700,
  int repetitions = 8,
  double weightKg = 50,
}) {
  final entryId = '$sessionId-entry';
  final setId = '$sessionId-set';
  final session = WorkoutSession(
    id: sessionId,
    ownerId: ownerId,
    name: name,
    startedAt: date,
    completedAt: date.add(Duration(seconds: durationSeconds)),
    status: WorkoutSessionStatus.completed,
    recordedDurationSeconds: durationSeconds,
    durationSource: WorkoutDurationSource.activeTimer,
    notes: null,
  );
  final sessionExercise = WorkoutSessionExercise(
    id: entryId,
    sessionId: sessionId,
    exercise: WorkoutExerciseReference(
      exerciseId: exercise.id,
      isCustom: false,
    ),
    order: 1,
    plannedSets: 3,
    targetRepetitions: repetitions,
    targetWeightKg: weightKg,
  );
  final set = WorkoutSet(
    id: setId,
    ownerId: ownerId,
    sessionExerciseId: entryId,
    setNumber: 1,
    repetitions: repetitions,
    weightKg: weightKg,
    isCompleted: true,
    createdAt: date,
    updatedAt: date,
  );
  return WorkoutAnalyticsRecord(
    session: session,
    exercise: sessionExercise,
    set: set,
    categoryId: exercise.categoryId,
  );
}

class _FakeAuthRepository implements AuthRepository {
  _FakeAuthRepository(this.events, {this.initialUserId = _ownerA});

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

class _FakeTemplates implements WorkoutTemplateRepository {
  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeWorkoutSets implements WorkoutSetRepository {
  _FakeWorkoutSets([this.byExercise = const {}]);

  final Map<String, List<WorkoutSet>> byExercise;

  @override
  Future<WorkoutResult<List<WorkoutSet>>> listSets(
    String sessionExerciseId,
  ) async => WorkoutSuccess(byExercise[sessionExerciseId] ?? const []);

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ControlledWorkoutRepo
    implements
        WorkoutSessionRepository,
        WorkoutHistoryRepository,
        WorkoutAnalyticsRepository {
  _ControlledWorkoutRepo({
    this.ownerProvider,
    Map<String, List<WorkoutAnalyticsRecord>>? recordsByOwner,
    List<WorkoutAnalyticsRecord>? staticRecords,
  }) : recordsByOwner = recordsByOwner ?? const {},
       staticRecords = staticRecords ?? const [];

  final String? Function()? ownerProvider;
  final Map<String, List<WorkoutAnalyticsRecord>> recordsByOwner;
  final List<WorkoutAnalyticsRecord> staticRecords;
  final List<Completer<WorkoutResult<WorkoutAnalyticsData>>>
  analyticsResponses = [];
  final List<(DateTime?, DateTime?)> analyticsQueries = [];
  int analyticsCalls = 0;
  int historyCalls = 0;

  List<WorkoutAnalyticsRecord> _activeRecords() {
    if (ownerProvider != null) {
      return recordsByOwner[ownerProvider!()] ?? const [];
    }
    return staticRecords;
  }

  @override
  Future<WorkoutResult<WorkoutAnalyticsData>> analytics({
    DateTime? from,
    DateTime? through,
  }) async {
    analyticsCalls++;
    analyticsQueries.add((from, through));
    if (analyticsResponses.length >= analyticsCalls) {
      return analyticsResponses[analyticsCalls - 1].future;
    }
    final active = _activeRecords();
    final filtered = active.where((record) {
      final started = record.session.startedAt.toUtc();
      if (from != null && started.isBefore(from.toUtc())) return false;
      if (through != null && !started.isBefore(through.toUtc())) return false;
      return true;
    }).toList();
    return WorkoutSuccess(WorkoutAnalyticsData(records: filtered));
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
    if (before != null) return const WorkoutSuccess([]);
    final sessions = <String, WorkoutSession>{
      for (final record in _activeRecords()) record.session.id: record.session,
    }.values.take(limit).toList();
    return WorkoutSuccess(sessions);
  }

  @override
  Future<WorkoutResult<WorkoutSession?>> getSession(String id) async {
    for (final record in _activeRecords()) {
      if (record.session.id == id) return WorkoutSuccess(record.session);
    }
    return const WorkoutSuccess(null);
  }

  @override
  Future<WorkoutResult<List<WorkoutSessionExercise>>> sessionExercises(
    String id,
  ) async => WorkoutSuccess(
    _activeRecords()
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

class _FakeFoodRepo implements FoodRepository {
  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeMealRepo implements MealRepository {
  _FakeMealRepo({required this.ownerProvider, this.entries = const []});

  final String? Function() ownerProvider;
  final List<MealEntry> entries;
  int listCalls = 0;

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
    final owner = currentUserId;
    if (owner == null) {
      return const MealRepositoryFailure(
        MealRepositoryFailureKind.unauthenticated,
      );
    }
    if (before != null) return const MealRepositorySuccess([]);
    final rows = entries
        .where(
          (entry) =>
              entry.ownerUserId == owner &&
              !entry.calendarDate.isBefore(from) &&
              !entry.calendarDate.isAfter(through),
        )
        .take(limit)
        .toList();
    return MealRepositorySuccess(rows);
  }

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeNutritionGoalsRepo implements NutritionGoalsRepository {
  _FakeNutritionGoalsRepo({required this.ownerProvider, this.goal});

  final String? Function() ownerProvider;
  final NutritionGoals? goal;

  @override
  String? get currentUserId => ownerProvider();

  @override
  Future<NutritionGoalsResult<NutritionGoals?>> loadCurrent() async {
    if (currentUserId == null) {
      return const NutritionGoalsFailure(
        NutritionGoalsFailureKind.unauthenticated,
      );
    }
    return NutritionGoalsSuccess(goal);
  }

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeWeightRecords implements WeightRecordRepository {
  _FakeWeightRecords(this.records);

  final List<WeightRecord> records;
  int listCalls = 0;
  int latestCalls = 0;

  @override
  Future<WeightResult<List<WeightRecord>>> listHistory({
    DateTime? from,
    DateTime? through,
    DateTime? beforeDate,
    String? beforeId,
    int limit = 30,
  }) async {
    listCalls++;
    if (beforeDate != null) return const WeightSuccess([]);
    return WeightSuccess(records.take(limit).toList());
  }

  @override
  Future<WeightResult<WeightRecord?>> getLatest() async {
    latestCalls++;
    return WeightSuccess(records.isEmpty ? null : records.first);
  }

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeWeightGoals implements WeightGoalRepository {
  @override
  Future<WeightResult<WeightGoal?>> getCurrent() async =>
      const WeightSuccess(null);

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakePhotoMetadata implements ProgressPhotoRepository {
  int pageCalls = 0;

  @override
  Future<ProgressPhotoResult<ProgressPhotoPage>> page(
    ProgressPhotoFilter filter,
  ) async {
    pageCalls++;
    return const ProgressPhotoSuccess(
      ProgressPhotoPage(
        photos: [],
        hasMore: false,
        nextDate: null,
        nextId: null,
      ),
    );
  }

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakePhotoStorage implements ProgressPhotoStorageRepository {
  @override
  Future<ProgressPhotoStorageResult<String>> signedViewUrl(
    ProgressPhoto photo, {
    Duration lifetime = const Duration(minutes: 10),
  }) async => const ProgressPhotoStorageSuccess('https://private.invalid/photo');

  @override
  Future<ProgressPhotoStorageResult<void>> upload(
    ProgressPhoto photo,
    Uint8List bytes,
  ) async => const ProgressPhotoStorageSuccess(null);

  @override
  Future<ProgressPhotoStorageResult<void>> delete(ProgressPhoto photo) async =>
      const ProgressPhotoStorageSuccess(null);
}

CardioActivity _cardioEntry({
  required String id,
  required String ownerId,
  required DateTime date,
  CardioActivityType type = CardioActivityType.running,
  int durationSeconds = 900,
  double distanceKm = 2.5,
  String? title,
}) => CardioActivity(
  id: id,
  ownerUserId: ownerId,
  activityType: type,
  activityAt: date,
  durationSeconds: durationSeconds,
  distanceKm: distanceKm,
  caloriesBurnedKcal: 180,
  title: title,
  createdAt: date,
  updatedAt: date,
);

void main() {
  const exercises = LocalExerciseRepository();
  final bench = exercises.getAllBuiltInExercises().first;
  final squat = exercises.getAllBuiltInExercises()[1];

  group('Workout & Cardio account-switch safety', () {
    testWidgets(
      'workout analytics discards late account A result and late error after direct A -> B account switch',
      (tester) async {
        final events = StreamController<AuthSession>.broadcast();
        final authRepository = _FakeAuthRepository(
          events.stream,
          initialUserId: _ownerA,
        );
        final sessionController = AuthSessionController(authRepository);
        await sessionController.start();

        final gateA1 = Completer<WorkoutResult<WorkoutAnalyticsData>>();
        final gateB1 = Completer<WorkoutResult<WorkoutAnalyticsData>>();
        final gateB2 = Completer<WorkoutResult<WorkoutAnalyticsData>>();
        final gateA2 = Completer<WorkoutResult<WorkoutAnalyticsData>>();
        final workoutRepo = _ControlledWorkoutRepo()
          ..analyticsResponses.addAll([gateA1, gateB1, gateB2, gateA2]);

        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: AppTheme.light,
              home: Scaffold(
                body: AuthRepositoryScope(
                  repository: authRepository,
                  sessionController: sessionController,
                  child: ProgressPage(
                    clock: () => _fixedNow,
                    repository: workoutRepo,
                    exercises: exercises,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(workoutRepo.analyticsCalls, 1);

        // Switch directly A -> B while A1 is still pending.
        events.add(
          const AuthSession(
            AuthSessionStatus.authenticated,
            userId: _ownerB,
          ),
        );
        await tester.pump();
        expect(workoutRepo.analyticsCalls, 2);

        // Resolve account B first with 1 completed workout (30m recorded duration).
        gateB1.complete(
          WorkoutSuccess(
            WorkoutAnalyticsData(
              records: [
                _workoutRecord(
                  squat,
                  sessionId: '123e4567-e89b-42d3-a456-426614174101',
                  ownerId: _ownerB,
                  name: 'Account B Squat',
                  date: _fixedNow.subtract(const Duration(days: 1)),
                  durationSeconds: 1800,
                ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Now resolve stale account A request with 3 sessions (total 2h 15m).
        gateA1.complete(
          WorkoutSuccess(
            WorkoutAnalyticsData(
              records: [
                _workoutRecord(
                  bench,
                  sessionId: '123e4567-e89b-42d3-a456-426614174102',
                  ownerId: _ownerA,
                  name: 'Account A Bench 1',
                  date: _fixedNow.subtract(const Duration(days: 1)),
                  durationSeconds: 2700,
                ),
                _workoutRecord(
                  bench,
                  sessionId: '123e4567-e89b-42d3-a456-426614174103',
                  ownerId: _ownerA,
                  name: 'Account A Bench 2',
                  date: _fixedNow.subtract(const Duration(days: 2)),
                  durationSeconds: 2700,
                ),
                _workoutRecord(
                  bench,
                  sessionId: '123e4567-e89b-42d3-a456-426614174104',
                  ownerId: _ownerA,
                  name: 'Account A Bench 3',
                  date: _fixedNow.subtract(const Duration(days: 3)),
                  durationSeconds: 2700,
                ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();

        await _jumpToSection(tester, 'Workouts');
        expect(find.text('Completed workouts'), findsOneWidget);
        expect(find.text('0h 30m'), findsOneWidget);
        expect(find.text('2h 15m'), findsNothing);

        // Next: start B2 via range switch to 7 days, switch B -> A, resolve A2 cleanly (1h 15m),
        // then complete stale B2 with failure: A2 data must remain intact with no retry error.
        await _scrollTo(
          tester,
          find.byKey(const Key('analytics_range_sevenDays')),
        );
        await tester.tap(find.byKey(const Key('analytics_range_sevenDays')));
        await tester.pump();
        expect(workoutRepo.analyticsCalls, 3);

        events.add(
          const AuthSession(
            AuthSessionStatus.authenticated,
            userId: _ownerA,
          ),
        );
        await tester.pump();
        expect(workoutRepo.analyticsCalls, 4);

        gateA2.complete(
          WorkoutSuccess(
            WorkoutAnalyticsData(
              records: [
                _workoutRecord(
                  bench,
                  sessionId: '123e4567-e89b-42d3-a456-426614174105',
                  ownerId: _ownerA,
                  name: 'Account A Fresh',
                  date: _fixedNow.subtract(const Duration(days: 1)),
                  durationSeconds: 4500,
                ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();

        gateB2.complete(const WorkoutFailure(WorkoutFailureKind.unavailable));
        await tester.pumpAndSettle();

        await _jumpToSection(tester, 'Workouts');
        expect(find.text('1h 15m'), findsOneWidget);
        expect(find.byKey(const Key('retry_workout_analytics')), findsNothing);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        sessionController.dispose();
        await events.close();
      },
    );

    testWidgets(
      'cardio analytics blocks stale account A completion after A -> B switch, clears on sign-out, and reloads on sign-in',
      (tester) async {
        final events = StreamController<AuthSession>.broadcast();
        final authRepository = _FakeAuthRepository(
          events.stream,
          initialUserId: _ownerA,
        );
        final sessionController = AuthSessionController(authRepository);
        await sessionController.start();

        final cardioGateA = Completer<CardioResult<CardioAnalytics>>();
        final cardioGateB = Completer<CardioResult<CardioAnalytics>>();
        final cardioRepo = FakeCardioActivityRepository(
          ownerId: _ownerA,
          clock: () => _fixedNow,
        )
          ..activities.add(
            _cardioEntry(
              id: '123e4567-e89b-42d3-a456-426614174201',
              ownerId: _ownerA,
              date: _fixedToday,
              durationSeconds: 1800,
              distanceKm: 5.0,
            ),
          )
          ..analyticsResponses.addAll([cardioGateA, cardioGateB]);

        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: AppTheme.light,
              home: Scaffold(
                body: AuthRepositoryScope(
                  repository: authRepository,
                  sessionController: sessionController,
                  child: CardioRepositoryScope(
                    repository: cardioRepo,
                    child: ProgressPage(
                      clock: () => _fixedNow,
                      exercises: exercises,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(cardioRepo.analyticsCalls, 1);

        // Switch directly A -> B while A is pending.
        events.add(
          const AuthSession(
            AuthSessionStatus.authenticated,
            userId: _ownerB,
          ),
        );
        await tester.pump();
        expect(cardioRepo.analyticsCalls, 2);

        cardioGateB.complete(
          const CardioSuccess(
            CardioAnalytics(
              activityCount: 1,
              durationSeconds: 420,
              distance: CardioMetricTotal(value: 1.5, recordedCount: 1),
              calories: CardioMetricTotal(value: 95, recordedCount: 1),
              byType: [
                CardioActivityTypeAnalytics(
                  activityType: CardioActivityType.cycling,
                  activityCount: 1,
                  durationSeconds: 420,
                  distance: CardioMetricTotal(value: 1.5, recordedCount: 1),
                  calories: CardioMetricTotal(value: 95, recordedCount: 1),
                ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Stale A result arrives later with 9 activities / 90 km.
        cardioGateA.complete(
          const CardioSuccess(
            CardioAnalytics(
              activityCount: 9,
              durationSeconds: 9000,
              distance: CardioMetricTotal(value: 90, recordedCount: 9),
              calories: CardioMetricTotal(value: 900, recordedCount: 9),
              byType: [],
            ),
          ),
        );
        await tester.pumpAndSettle();

        await _jumpToSection(tester, 'Cardio');
        expect(find.text('1.50 km'), findsWidgets);
        expect(find.text('90.00 km'), findsNothing);

        // Sign out clears sensitive account-specific cardio analytics.
        events.add(const AuthSession(AuthSessionStatus.unauthenticated));
        await tester.pumpAndSettle();
        expect(find.text('1.50 km'), findsNothing);
        expect(
          find.text('Sign in again to view cardio progress.'),
          findsOneWidget,
        );

        // Sign back in reloads owner A data (no longer gated).
        events.add(
          const AuthSession(
            AuthSessionStatus.authenticated,
            userId: _ownerA,
          ),
        );
        await tester.pumpAndSettle();
        expect(cardioRepo.analyticsCalls, 3);
        await _jumpToSection(tester, 'Cardio');
        expect(find.text('5.00 km'), findsWidgets);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        sessionController.dispose();
        await events.close();
      },
    );
  });

  group('Repository rebinding & cleanup', () {
    testWidgets(
      'replacing scoped repositories rebinds affected slices, cancels old streams/requests, and preserves stable slices',
      (tester) async {
        final events = StreamController<AuthSession>.broadcast();
        final authRepository = _FakeAuthRepository(
          events.stream,
          initialUserId: _ownerA,
        );
        final sessionController = AuthSessionController(authRepository);
        await sessionController.start();

        final workoutA = _ControlledWorkoutRepo(
          staticRecords: [
            _workoutRecord(
              bench,
              sessionId: '123e4567-e89b-42d3-a456-426614174301',
              ownerId: _ownerA,
              name: 'Workout A',
              date: _fixedNow.subtract(const Duration(days: 1)),
              durationSeconds: 1200,
            ),
          ],
        );
        final workoutB = _ControlledWorkoutRepo(
          staticRecords: [
            _workoutRecord(
              squat,
              sessionId: '123e4567-e89b-42d3-a456-426614174302',
              ownerId: _ownerA,
              name: 'Workout B',
              date: _fixedNow.subtract(const Duration(days: 1)),
              durationSeconds: 5100,
            ),
          ],
        );
        final cardioA = FakeCardioActivityRepository(
          ownerId: _ownerA,
          clock: () => _fixedNow,
        )..activities.add(
          _cardioEntry(
            id: '123e4567-e89b-42d3-a456-426614174303',
            ownerId: _ownerA,
            date: _fixedToday,
            distanceKm: 3.3,
          ),
        );
        final cardioB = FakeCardioActivityRepository(
          ownerId: _ownerA,
          clock: () => _fixedNow,
        )..activities.add(
          _cardioEntry(
            id: '123e4567-e89b-42d3-a456-426614174304',
            ownerId: _ownerA,
            date: _fixedToday,
            distanceKm: 7.7,
          ),
        );

        final stepsGateC = Completer<void>();
        final stepsA = FakeDailyStepsRepository(now: _fixedNow)
          ..records['2026-12-10'] = DailyStepRecord(
            id: '123e4567-e89b-42d3-a456-426614174305',
            ownerUserId: _ownerA,
            calendarDate: _fixedToday,
            stepCount: 4100,
            source: StepRecordingSource.manual,
            createdAt: _fixedToday,
            updatedAt: _fixedToday,
          );
        final stepsC = FakeDailyStepsRepository(now: _fixedNow)
          ..listGate = stepsGateC
          ..records['2026-12-10'] = DailyStepRecord(
            id: '123e4567-e89b-42d3-a456-426614174306',
            ownerUserId: _ownerA,
            calendarDate: _fixedToday,
            stepCount: 9999,
            source: StepRecordingSource.manual,
            createdAt: _fixedToday,
            updatedAt: _fixedToday,
          );
        final stepsD = FakeDailyStepsRepository(now: _fixedNow)
          ..records['2026-12-10'] = DailyStepRecord(
            id: '123e4567-e89b-42d3-a456-426614174307',
            ownerUserId: _ownerA,
            calendarDate: _fixedToday,
            stepCount: 6200,
            source: StepRecordingSource.manual,
            createdAt: _fixedToday,
            updatedAt: _fixedToday,
          );

        final hydrationA = FakeHydrationRepository()
          ..records.add(
            HydrationEntry(
              id: '123e4567-e89b-42d3-a456-426614174308',
              userId: _ownerA,
              amountMl: 750,
              consumedDate: _fixedToday,
              consumedAt: _fixedToday,
              createdAt: _fixedToday,
              updatedAt: _fixedToday,
            ),
          );
        final hydrationB = FakeHydrationRepository()
          ..records.add(
            HydrationEntry(
              id: '123e4567-e89b-42d3-a456-426614174309',
              userId: _ownerA,
              amountMl: 1450,
              consumedDate: _fixedToday,
              consumedAt: _fixedToday,
              createdAt: _fixedToday,
              updatedAt: _fixedToday,
            ),
          );

        final weightRecordsA = _FakeWeightRecords([
          WeightRecord(
            id: '123e4567-e89b-42d3-a456-426614174310',
            ownerUserId: _ownerA,
            weightKg: 71.2,
            measuredOn: _fixedToday,
            createdAt: _fixedToday,
            updatedAt: _fixedToday,
          ),
        ]);
        final weightRecordsB = _FakeWeightRecords([
          WeightRecord(
            id: '123e4567-e89b-42d3-a456-426614174311',
            ownerUserId: _ownerA,
            weightKg: 82.4,
            measuredOn: _fixedToday,
            createdAt: _fixedToday,
            updatedAt: _fixedToday,
          ),
        ]);
        final weightRepoA = WeightRepositories(
          records: weightRecordsA,
          goals: _FakeWeightGoals(),
          authenticatedUserId: () => sessionController.userId,
        );
        final weightRepoB = WeightRepositories(
          records: weightRecordsB,
          goals: _FakeWeightGoals(),
          authenticatedUserId: () => sessionController.userId,
        );

        final mealA = _FakeMealRepo(ownerProvider: () => sessionController.userId);
        final nutritionGoalsA = _FakeNutritionGoalsRepo(
          ownerProvider: () => sessionController.userId,
        );
        final photoMetaA = _FakePhotoMetadata();
        final photoRepoA = ProgressPhotoRepositories(
          metadata: photoMetaA,
          storage: _FakePhotoStorage(),
          authenticatedUserId: () => sessionController.userId,
        );

        final weeklyOwnerStreamA = StreamController<String?>.broadcast();
        final weeklyOwnerStreamB = StreamController<String?>.broadcast();
        final weeklyRepoA = HomeDashboardRepository(
          currentUserId: () => sessionController.userId,
          cardio: cardioA,
          authenticatedUserChanges: weeklyOwnerStreamA.stream,
          clock: () => _fixedNow,
        );
        final weeklyRepoB = HomeDashboardRepository(
          currentUserId: () => sessionController.userId,
          cardio: cardioB,
          authenticatedUserChanges: weeklyOwnerStreamB.stream,
          clock: () => _fixedNow,
        );

        final workoutReposA = WorkoutRepositories(
          templates: _FakeTemplates(),
          sessions: workoutA,
          sets: _FakeWorkoutSets(),
        );
        final workoutReposB = WorkoutRepositories(
          templates: _FakeTemplates(),
          sessions: workoutB,
          sets: _FakeWorkoutSets(),
        );

        Widget harness({
          required WorkoutRepositories workouts,
          required CardioActivityRepository cardio,
          required FakeDailyStepsRepository steps,
          required FakeHydrationRepository hydration,
          required WeightRepositories weight,
          required HomeDashboardRepository weekly,
        }) => _reducedMotionApp(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: AuthRepositoryScope(
                repository: authRepository,
                sessionController: sessionController,
                child: WorkoutRepositoryScope(
                  repositories: workouts,
                  child: CardioRepositoryScope(
                    repository: cardio,
                    child: DailyStepsRepositoryScope(
                      repository: steps,
                      child: HydrationRepositoryScope(
                        entries: hydration.entryRepository,
                        goals: hydration.goalRepository,
                        child: WeightRepositoryScope(
                          repositories: weight,
                          child: FoodRepositoryScope(
                            repository: _FakeFoodRepo(),
                            mealRepository: mealA,
                            nutritionGoalsRepository: nutritionGoalsA,
                            child: HomeDashboardRepositoryScope(
                              repository: weekly,
                              child: ProgressPhotoRepositoryScope(
                                repositories: photoRepoA,
                                child: ProgressPage(
                                  clock: () => _fixedNow,
                                  exercises: exercises,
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
            ),
          ),
        );

        await tester.pumpWidget(
          harness(
            workouts: workoutReposA,
            cardio: cardioA,
            steps: stepsA,
            hydration: hydrationA,
            weight: weightRepoA,
            weekly: weeklyRepoA,
          ),
        );
        await tester.pumpAndSettle();

        expect(workoutA.analyticsCalls, 1);
        expect(cardioA.analyticsCalls, 1);
        expect(stepsA.listCalls, 1);
        expect(hydrationA.historyCalls, 1);
        expect(weightRecordsA.listCalls, 1);
        expect(mealA.listCalls, 1);
        expect(photoMetaA.pageCalls, 1);
        expect(weeklyOwnerStreamA.hasListener, isTrue);

        // 1. Replace ONLY workout + cardio: steps/hydration/weight/nutrition/photo must NOT reload.
        await tester.pumpWidget(
          harness(
            workouts: workoutReposB,
            cardio: cardioB,
            steps: stepsA,
            hydration: hydrationA,
            weight: weightRepoA,
            weekly: weeklyRepoA,
          ),
        );
        await tester.pumpAndSettle();

        expect(workoutB.analyticsCalls, 1);
        expect(cardioB.analyticsCalls, 1);
        expect(stepsA.listCalls, 1);
        expect(hydrationA.historyCalls, 1);
        expect(weightRecordsA.listCalls, 1);
        expect(mealA.listCalls, 1);
        expect(photoMetaA.pageCalls, 1);

        await _jumpToSection(tester, 'Workouts');
        expect(find.text('1h 25m'), findsOneWidget);
        await _jumpToSection(tester, 'Cardio');
        expect(find.text('7.70 km'), findsWidgets);

        // 2. Replace Steps to slow stepsC, then immediately to stepsD: stale stepsC must not overwrite stepsD.
        await tester.pumpWidget(
          harness(
            workouts: workoutReposB,
            cardio: cardioB,
            steps: stepsC,
            hydration: hydrationA,
            weight: weightRepoA,
            weekly: weeklyRepoA,
          ),
        );
        await tester.pump();
        expect(stepsC.listCalls, 1);

        await tester.pumpWidget(
          harness(
            workouts: workoutReposB,
            cardio: cardioB,
            steps: stepsD,
            hydration: hydrationA,
            weight: weightRepoA,
            weekly: weeklyRepoA,
          ),
        );
        await tester.pumpAndSettle();

        stepsGateC.complete();
        await tester.pumpAndSettle();

        await _jumpToSection(tester, 'Daily activity');
        expect(find.text('6,200'), findsWidgets);
        expect(find.text('9,999'), findsNothing);

        // 3. Replace Hydration, Weight, and Weekly repository (and ensure old weekly owner stream detaches cleanly).
        await tester.pumpWidget(
          harness(
            workouts: workoutReposB,
            cardio: cardioB,
            steps: stepsD,
            hydration: hydrationB,
            weight: weightRepoB,
            weekly: weeklyRepoB,
          ),
        );
        await tester.pumpAndSettle();

        expect(hydrationB.historyCalls, 1);
        expect(weightRecordsB.listCalls, 1);
        expect(weeklyOwnerStreamA.hasListener, isFalse);
        expect(weeklyOwnerStreamB.hasListener, isTrue);

        await _jumpToSection(tester, 'Weight');
        expect(
          tester
              .widget<Text>(find.byKey(const Key('progress_weight_latest')))
              .data,
          contains('82.4'),
        );
        await _jumpToSection(tester, 'Daily activity');
        expect(find.text('1,450 ml'), findsWidgets);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        expect(weeklyOwnerStreamB.hasListener, isFalse);
        weeklyRepoA.dispose();
        weeklyRepoB.dispose();
        sessionController.dispose();
        await weeklyOwnerStreamA.close();
        await weeklyOwnerStreamB.close();
        await events.close();
      },
    );

    testWidgets(
      'replacing direct ProgressPage widget repository overrides triggers didUpdateWidget rebind without refreshVersion bump',
      (tester) async {
        final workoutA = _ControlledWorkoutRepo(
          staticRecords: [
            _workoutRecord(
              bench,
              sessionId: '123e4567-e89b-42d3-a456-426614174351',
              ownerId: _ownerA,
              name: 'Override A',
              date: _fixedNow.subtract(const Duration(days: 1)),
              durationSeconds: 1800,
            ),
          ],
        );
        final workoutB = _ControlledWorkoutRepo(
          staticRecords: [
            _workoutRecord(
              squat,
              sessionId: '123e4567-e89b-42d3-a456-426614174352',
              ownerId: _ownerA,
              name: 'Override B',
              date: _fixedNow.subtract(const Duration(days: 1)),
              durationSeconds: 3600,
            ),
          ],
        );
        final cardioA = FakeCardioActivityRepository(
          ownerId: _ownerA,
          clock: () => _fixedNow,
        )..activities.add(
          _cardioEntry(
            id: '123e4567-e89b-42d3-a456-426614174353',
            ownerId: _ownerA,
            date: _fixedToday,
            distanceKm: 2.25,
          ),
        );
        final cardioB = FakeCardioActivityRepository(
          ownerId: _ownerA,
          clock: () => _fixedNow,
        )..activities.add(
          _cardioEntry(
            id: '123e4567-e89b-42d3-a456-426614174354',
            ownerId: _ownerA,
            date: _fixedToday,
            distanceKm: 8.85,
          ),
        );

        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: AppTheme.light,
              home: Scaffold(
                body: ProgressPage(
                  clock: () => _fixedNow,
                  repository: workoutA,
                  cardioRepository: cardioA,
                  exercises: exercises,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await _jumpToSection(tester, 'Workouts');
        expect(find.text('0h 30m'), findsOneWidget);
        await _jumpToSection(tester, 'Cardio');
        expect(find.text('2.25 km'), findsWidgets);

        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: AppTheme.light,
              home: Scaffold(
                body: ProgressPage(
                  clock: () => _fixedNow,
                  repository: workoutB,
                  cardioRepository: cardioB,
                  exercises: exercises,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await _jumpToSection(tester, 'Workouts');
        expect(find.text('1h 0m'), findsOneWidget);
        await _jumpToSection(tester, 'Cardio');
        expect(find.text('8.85 km'), findsWidgets);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Activity History ownership & navigation', () {
    testWidgets(
      'follows AuthSessionController directly, ignores unrelated photo/weekly streams, clears on switch/sign-out, and opens workout details',
      (tester) async {
        final events = StreamController<AuthSession>.broadcast();
        final authRepository = _FakeAuthRepository(
          events.stream,
          initialUserId: _ownerA,
        );
        final sessionController = AuthSessionController(authRepository);
        await sessionController.start();

        final photoOwnerStream = StreamController<String?>.broadcast();
        final weeklyOwnerStream = StreamController<String?>.broadcast();

        final recordA = _workoutRecord(
          bench,
          sessionId: '123e4567-e89b-42d3-a456-426614174401',
          ownerId: _ownerA,
          name: 'Alpha Morning Lift',
          date: _fixedNow.subtract(const Duration(days: 1)),
        );
        final recordB = _workoutRecord(
          squat,
          sessionId: '123e4567-e89b-42d3-a456-426614174402',
          ownerId: _ownerB,
          name: 'Bravo Evening Squat',
          date: _fixedNow.subtract(const Duration(days: 1)),
        );

        final workouts = _ControlledWorkoutRepo(
          ownerProvider: () => sessionController.userId,
          recordsByOwner: {
            _ownerA: [recordA],
            _ownerB: [recordB],
          },
        );
        final workoutSets = _FakeWorkoutSets({
          recordA.exercise!.id: [recordA.set!],
          recordB.exercise!.id: [recordB.set!],
        });
        final photoRepo = ProgressPhotoRepositories(
          metadata: _FakePhotoMetadata(),
          storage: _FakePhotoStorage(),
          authenticatedUserId: () => sessionController.userId,
          authenticatedUserChanges: photoOwnerStream.stream,
        );
        final weeklyRepo = HomeDashboardRepository(
          currentUserId: () => sessionController.userId,
          authenticatedUserChanges: weeklyOwnerStream.stream,
          clock: () => _fixedNow,
        );

        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: AppTheme.light,
              home: Scaffold(
                body: AuthRepositoryScope(
                  repository: authRepository,
                  sessionController: sessionController,
                  child: WorkoutRepositoryScope(
                    repositories: WorkoutRepositories(
                      templates: _FakeTemplates(),
                      sessions: workouts,
                      sets: workoutSets,
                    ),
                    child: HomeDashboardRepositoryScope(
                      repository: weeklyRepo,
                      child: ProgressPhotoRepositoryScope(
                        repositories: photoRepo,
                        child: ProgressPage(
                          clock: () => _fixedNow,
                          exercises: exercises,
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

        final historyA = find.byKey(
          Key('progress_activity_workouts:${recordA.session.id}'),
        );
        await _scrollTo(tester, historyA);
        expect(historyA, findsOneWidget);
        expect(find.text('Alpha Morning Lift'), findsOneWidget);

        final historyCallsBeforeStreamNoise = workouts.historyCalls;
        // Unrelated owner emissions on photo/weekly streams must NOT hijack Activity History.
        photoOwnerStream.add(_ownerB);
        weeklyOwnerStream.add(_ownerB);
        await tester.pumpAndSettle();
        expect(workouts.historyCalls, historyCallsBeforeStreamNoise);
        expect(historyA, findsOneWidget);

        // Real account switch via AuthSessionController clears A immediately and loads B.
        events.add(
          const AuthSession(
            AuthSessionStatus.authenticated,
            userId: _ownerB,
          ),
        );
        await tester.pump();
        expect(historyA, findsNothing);

        await tester.pumpAndSettle();
        final historyB = find.byKey(
          Key('progress_activity_workouts:${recordB.session.id}'),
        );
        expect(historyB, findsOneWidget);
        expect(find.text('Bravo Evening Squat'), findsOneWidget);

        // Tapping B navigates to WorkoutSessionDetailsPage.
        await _scrollTo(tester, historyB);
        await tester.tap(historyB);
        await tester.pumpAndSettle();
        expect(find.byType(WorkoutSessionDetailsPage), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();

        // Sign out clears Activity History immediately.
        events.add(const AuthSession(AuthSessionStatus.unauthenticated));
        await tester.pumpAndSettle();
        expect(historyB, findsNothing);
        expect(find.text('Sign in to view activity history.'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        weeklyRepo.dispose();
        sessionController.dispose();
        await photoOwnerStream.close();
        await weeklyOwnerStream.close();
        await events.close();
      },
    );
  });

  group('Date-range selection & Goal Completion cap disclosure', () {
    testWidgets(
      'supports 7d/30d/90d/All history, switches Workout Frequency to weekly buckets for 90d/All, invalidates stale range switches, and discloses Goal Completion 30-day cap',
      (tester) async {
        final workoutGate90 = Completer<WorkoutResult<WorkoutAnalyticsData>>();
        final workoutRepo = _ControlledWorkoutRepo(
          staticRecords: [
            _workoutRecord(
              bench,
              sessionId: '123e4567-e89b-42d3-a456-426614174501',
              ownerId: _ownerA,
              name: 'Range Session',
              date: _fixedNow.subtract(const Duration(days: 2)),
              durationSeconds: 3600,
            ),
          ],
        );
        final cardioRepo = FakeCardioActivityRepository(
          ownerId: _ownerA,
          clock: () => _fixedNow,
        )..activities.add(
          _cardioEntry(
            id: '123e4567-e89b-42d3-a456-426614174502',
            ownerId: _ownerA,
            date: _fixedToday,
            distanceKm: 4.2,
          ),
        );

        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: AppTheme.light,
              home: Scaffold(
                body: CardioRepositoryScope(
                  repository: cardioRepo,
                  child: ProgressPage(
                    clock: () => _fixedNow,
                    repository: workoutRepo,
                    exercises: exercises,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('goal_completion_range_cap_note')),
          findsNothing,
        );

        // Select 90 days -> verifies weekly Workout Frequency aggregation + cap disclosure.
        final ninetyChip = find.byKey(const Key('analytics_range_ninetyDays'));
        await _scrollTo(tester, ninetyChip);
        await tester.tap(ninetyChip);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('goal_completion_range_cap_note')),
          findsOneWidget,
        );
        expect(
          find.text(
            'Showing latest 30 days (maximum goal-completion window) while 90 days is selected.',
          ),
          findsOneWidget,
        );
        expect(find.text('30 days vs current targets'), findsOneWidget);
        expect(
          find.text('Completed strength sessions per week · rest weeks marked'),
          findsOneWidget,
        );
        expect(
          cardioRepo.analyticsQueries.last.$1,
          DateTime(_fixedNow.year, _fixedNow.month, _fixedNow.day + 1 - 90),
        );

        // Select All history -> verifies unbounded query + updated cap disclosure.
        final allChip = find.byKey(const Key('analytics_range_allHistory'));
        await _scrollTo(tester, allChip);
        await tester.tap(allChip);
        await tester.pumpAndSettle();

        expect(
          find.text(
            'Showing latest 30 days (maximum goal-completion window) while All history is selected.',
          ),
          findsOneWidget,
        );
        expect(cardioRepo.analyticsQueries.last.$1, isNull);
        expect(workoutRepo.analyticsQueries.last.$1, isNull);
        expect(
          find.text('Completed strength sessions per week · rest weeks marked'),
          findsOneWidget,
        );

        // Rapid range switch invalidation: gate 90d (call 4), immediately tap 7d (call 5).
        workoutRepo.analyticsResponses
          ..add(Completer<WorkoutResult<WorkoutAnalyticsData>>()) // call 1 unused
          ..add(Completer<WorkoutResult<WorkoutAnalyticsData>>()) // call 2 unused
          ..add(Completer<WorkoutResult<WorkoutAnalyticsData>>()) // call 3 unused
          ..add(workoutGate90); // call 4 = 90 days

        await _scrollTo(tester, ninetyChip);
        await tester.tap(ninetyChip);
        await tester.pump();
        expect(workoutRepo.analyticsCalls, 4);

        final sevenChip = find.byKey(const Key('analytics_range_sevenDays'));
        await _scrollTo(tester, sevenChip);
        await tester.tap(sevenChip);
        await tester.pumpAndSettle();
        expect(workoutRepo.analyticsCalls, 5);
        expect(
          find.byKey(const Key('goal_completion_range_cap_note')),
          findsNothing,
        );

        // Resolve stale 90d request with bogus 5h 0m -> 7d 1h 0m must remain intact.
        workoutGate90.complete(
          WorkoutSuccess(
            WorkoutAnalyticsData(
              records: [
                _workoutRecord(
                  bench,
                  sessionId: '123e4567-e89b-42d3-a456-426614174509',
                  ownerId: _ownerA,
                  name: 'Stale 90d',
                  date: _fixedNow.subtract(const Duration(days: 1)),
                  durationSeconds: 18000,
                ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();

        await _jumpToSection(tester, 'Workouts');
        expect(find.text('1h 0m'), findsOneWidget);
        expect(find.text('5h 0m'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
