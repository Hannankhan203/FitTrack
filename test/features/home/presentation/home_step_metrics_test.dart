import 'dart:async';

import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/auth/presentation/auth_repository_scope.dart';
import 'package:fittrack/features/home/domain/home_dashboard_repository.dart';
import 'package:fittrack/features/home/presentation/home_page.dart';
import 'package:fittrack/features/profile/domain/fitness_profile.dart';
import 'package:fittrack/features/profile/domain/personal_profile.dart';
import 'package:fittrack/features/profile/domain/profile_data_repositories.dart';
import 'package:fittrack/features/profile/domain/profile_data_result.dart';
import 'package:fittrack/features/profile/domain/profile_repository.dart';
import 'package:fittrack/features/profile/domain/profile_values.dart';
import 'package:fittrack/features/profile/presentation/profile_repository_scope.dart';
import 'package:fittrack/features/steps/domain/daily_step_record.dart';
import 'package:fittrack/features/steps/domain/daily_steps_values.dart';
import 'package:fittrack/features/steps/domain/step_goal.dart';
import 'package:fittrack/features/steps/domain/step_tracking_models.dart';
import 'package:fittrack/features/steps/presentation/automatic_step_tracker_controller.dart';
import 'package:fittrack/features/steps/presentation/automatic_step_tracker_scope.dart';
import 'package:fittrack/features/steps/presentation/daily_steps_page.dart';
import 'package:fittrack/features/steps/presentation/daily_steps_repository_scope.dart';
import 'package:fittrack/features/weight/domain/weight_goal.dart';
import 'package:fittrack/features/weight/domain/weight_record.dart';
import 'package:fittrack/features/weight/domain/weight_repository.dart';
import 'package:fittrack/features/weight/presentation/weight_repository_scope.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../fakes/fake_auth_repository.dart';
import '../../../fakes/fake_profile_repositories.dart';
import '../../steps/support/fake_daily_steps_repository.dart';

const _ownerA = '123e4567-e89b-42d3-a456-426614174000';
const _ownerB = '123e4567-e89b-42d3-a456-426614174001';

DateTime _today() {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
}

DailyStepRecord _stepRecord(
  int count, {
  String owner = _ownerA,
  StepRecordingSource source = StepRecordingSource.manual,
  DateTime? updatedAt,
}) {
  final ts = (updatedAt ?? DateTime.utc(2026, 12, 29, 8)).toUtc();
  return DailyStepRecord(
    id: '123e4567-e89b-42d3-a456-426614174110',
    ownerUserId: owner,
    calendarDate: stepsCalendarDate(_today()),
    stepCount: count,
    source: source,
    createdAt: ts,
    updatedAt: ts,
  );
}

StepGoal _goal(int target, {String owner = _ownerA}) => StepGoal(
  userId: owner,
  dailyTarget: target,
  createdAt: DateTime.utc(2026, 1, 1),
  updatedAt: DateTime.utc(2026, 1, 1),
);

PersonalProfile _personalProfile({
  String owner = _ownerA,
  double? heightCm = 170,
  MeasurementSystem unit = MeasurementSystem.metric,
}) => PersonalProfile(
  userId: owner,
  fullName: owner == _ownerA ? 'Alex Morgan' : 'Jamie Lee',
  preferredMeasurementUnit: unit,
  heightCm: heightCm,
);

FitnessProfile _fitnessProfile({
  String owner = _ownerA,
  double? currentWeightKg = 80,
}) => FitnessProfile(
  userId: owner,
  preferredWeightUnit: WeightUnit.kg,
  currentWeightKg: currentWeightKg,
);

WeightRecord _weightRecord(double kg, {String owner = _ownerA}) => WeightRecord(
  id: '123e4567-e89b-42d3-a456-426614174130',
  ownerUserId: owner,
  weightKg: kg,
  measuredOn: stepsCalendarDate(_today()),
  createdAt: DateTime.utc(2026, 12, 29, 7),
  updatedAt: DateTime.utc(2026, 12, 29, 7),
);

class _FakeWeightRecords implements WeightRecordRepository {
  _FakeWeightRecords({this.latest});

  WeightRecord? latest;
  Completer<void>? gate;

  @override
  Future<WeightResult<WeightRecord?>> getLatest() async {
    await gate?.future;
    return WeightSuccess(latest);
  }

  @override
  Future<WeightResult<WeightRecord>> create(WeightRecordDraft draft) =>
      throw UnimplementedError();

  @override
  Future<WeightResult<void>> delete(
    String id, {
    required DateTime expectedUpdatedAt,
  }) => throw UnimplementedError();

  @override
  Future<WeightResult<WeightRecord?>> get(String id) =>
      throw UnimplementedError();

  @override
  Future<WeightResult<List<WeightRecord>>> listHistory({
    DateTime? from,
    DateTime? through,
    DateTime? beforeDate,
    String? beforeId,
    int limit = 30,
  }) => throw UnimplementedError();

  @override
  Future<WeightResult<WeightRecord>> update(
    String id,
    WeightRecordDraft draft, {
    required DateTime expectedUpdatedAt,
  }) => throw UnimplementedError();
}

class _FakeWeightGoals implements WeightGoalRepository {
  @override
  Future<WeightResult<WeightGoal>> create(WeightGoalDraft draft) =>
      throw UnimplementedError();

  @override
  Future<WeightResult<WeightGoal?>> getCurrent() async =>
      const WeightSuccess(null);

  @override
  Future<WeightResult<WeightGoal>> update(
    String id,
    WeightGoalDraft draft, {
    required DateTime expectedUpdatedAt,
  }) => throw UnimplementedError();
}

class _FakeTracker extends ChangeNotifier
    implements AutomaticStepTrackerController {
  _FakeTracker(this._snapshot);

  AutomaticStepTrackingSnapshot _snapshot;

  @override
  AutomaticStepTrackingSnapshot get snapshot => _snapshot;

  void emit(AutomaticStepTrackingSnapshot next) {
    _snapshot = next;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _wrapHome({
  required HomeDashboardRepository dashboardRepo,
  required FakeDailyStepsRepository stepsRepo,
  FakeProfileRepositories? profileRepos,
  ProfileDataRepositories? profileBundle,
  required WeightRepositories weightRepos,
  AuthSessionController? sessionController,
  AutomaticStepTrackerController? tracker,
  double textScale = 1.0,
}) {
  Widget page = Scaffold(
    body: HomePage(
      dashboardRepository: dashboardRepo,
      trackingController: tracker,
      clock: _today,
    ),
  );
  if (tracker != null) {
    page = AutomaticStepTrackerScope(controller: tracker, child: page);
  }
  if (sessionController != null) {
    page = AuthRepositoryScope(
      repository: null,
      sessionController: sessionController,
      child: page,
    );
  }
  return FitTrackMotionScope(
    config: const FitTrackMotionConfig(reducedMotion: true),
    child: ProfileRepositoryScope(
      repositories: profileBundle ?? profileRepos?.bundle,
      child: WeightRepositoryScope(
        repositories: weightRepos,
        child: DailyStepsRepositoryScope(
          repository: stepsRepo,
          child: MaterialApp(
            theme: AppTheme.light,
            darkTheme: AppTheme.dark,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!,
            ),
            home: page,
          ),
        ),
      ),
    ),
  );
}

String? _textOf(WidgetTester tester, Key key) =>
    tester.widget<Text>(find.byKey(key)).data;

void main() {
  group('HomePage step walking metrics', () {
    testWidgets(
      'displays compact distance and active calorie estimate and matches DailyStepsPage',
      (tester) async {
        final stepsRepo = FakeDailyStepsRepository()
          ..goal = _goal(10000)
          ..records[formatStepsDate(_today())] = _stepRecord(8000);
        final profileRepos = FakeProfileRepositories(
          existingProfile: _personalProfile(heightCm: 170),
          existingFitnessProfile: _fitnessProfile(currentWeightKg: 80),
        );
        profileRepos.profile.ownerUserId = _ownerA;
        profileRepos.fitness.ownerUserId = _ownerA;
        final weightRecords = _FakeWeightRecords(latest: _weightRecord(70));
        final weightRepos = WeightRepositories(
          records: weightRecords,
          goals: _FakeWeightGoals(),
          authenticatedUserId: () => _ownerA,
        );
        final dashboardRepo = HomeDashboardRepository(
          currentUserId: () => _ownerA,
          steps: stepsRepo,
          weight: weightRepos,
          clock: _today,
        );
        addTearDown(dashboardRepo.dispose);

        await tester.pumpWidget(
          _wrapHome(
            dashboardRepo: dashboardRepo,
            stepsRepo: stepsRepo,
            profileRepos: profileRepos,
            weightRepos: weightRepos,
          ),
        );
        await tester.pumpAndSettle();

        expect(
          _textOf(tester, const Key('home_overview_steps_estimate')),
          'Est. 5.63 km · ~197 kcal',
        );
        expect(find.byKey(const Key('home_overview_workouts')), findsOneWidget);
        expect(find.byKey(const Key('home_overview_calories')), findsOneWidget);
        expect(find.byKey(const Key('home_overview_water')), findsOneWidget);
        expect(find.byKey(const Key('home_overview_weight')), findsOneWidget);
        expect(find.byKey(const Key('home_daily_goals_card')), findsOneWidget);

        // Open Daily Steps from Home and confirm exact matching estimates.
        await tester.tap(find.byKey(const Key('home_overview_steps')));
        await tester.pumpAndSettle();
        expect(find.byType(DailyStepsPage), findsOneWidget);
        expect(
          _textOf(tester, const Key('daily_steps_estimated_distance')),
          '5.63 km',
        );
        expect(
          _textOf(tester, const Key('daily_steps_estimated_calories')),
          '197 kcal',
        );
      },
    );

    testWidgets('omits calorie value when weight is unavailable', (
      tester,
    ) async {
      final stepsRepo = FakeDailyStepsRepository()
        ..records[formatStepsDate(_today())] = _stepRecord(8000);
      final profileRepos = FakeProfileRepositories(
        existingProfile: _personalProfile(heightCm: 170),
        existingFitnessProfile: _fitnessProfile(currentWeightKg: null),
      );
      profileRepos.profile.ownerUserId = _ownerA;
      profileRepos.fitness.ownerUserId = _ownerA;
      final weightRepos = WeightRepositories(
        records: _FakeWeightRecords(latest: null),
        goals: _FakeWeightGoals(),
        authenticatedUserId: () => _ownerA,
      );
      final dashboardRepo = HomeDashboardRepository(
        currentUserId: () => _ownerA,
        steps: stepsRepo,
        weight: weightRepos,
        clock: _today,
      );
      addTearDown(dashboardRepo.dispose);

      await tester.pumpWidget(
        _wrapHome(
          dashboardRepo: dashboardRepo,
          stepsRepo: stepsRepo,
          profileRepos: profileRepos,
          weightRepos: weightRepos,
        ),
      );
      await tester.pumpAndSettle();

      expect(
        _textOf(tester, const Key('home_overview_steps_estimate')),
        'Est. 5.63 km',
      );
    });

    testWidgets(
      'formats imperial units and falls back to FitnessProfile weight',
      (tester) async {
        final stepsRepo = FakeDailyStepsRepository()
          ..records[formatStepsDate(_today())] = _stepRecord(8000);
        final profileRepos = FakeProfileRepositories(
          existingProfile: _personalProfile(
            heightCm: 170,
            unit: MeasurementSystem.imperial,
          ),
          existingFitnessProfile: _fitnessProfile(currentWeightKg: 70),
        );
        profileRepos.profile.ownerUserId = _ownerA;
        profileRepos.fitness.ownerUserId = _ownerA;
        final weightRepos = WeightRepositories(
          records: _FakeWeightRecords(latest: null),
          goals: _FakeWeightGoals(),
          authenticatedUserId: () => _ownerA,
        );
        final dashboardRepo = HomeDashboardRepository(
          currentUserId: () => _ownerA,
          steps: stepsRepo,
          weight: weightRepos,
          clock: _today,
        );
        addTearDown(dashboardRepo.dispose);

        await tester.pumpWidget(
          _wrapHome(
            dashboardRepo: dashboardRepo,
            stepsRepo: stepsRepo,
            profileRepos: profileRepos,
            weightRepos: weightRepos,
          ),
        );
        await tester.pumpAndSettle();

        expect(
          _textOf(tester, const Key('home_overview_steps_estimate')),
          'Est. 3.50 mi · ~197 kcal',
        );
      },
    );

    testWidgets(
      'shows zero estimates for recorded zero and hides line for unrecorded day',
      (tester) async {
        final stepsRepo = FakeDailyStepsRepository()
          ..records[formatStepsDate(_today())] = _stepRecord(0);
        final profileRepos = FakeProfileRepositories(
          existingProfile: _personalProfile(heightCm: 170),
          existingFitnessProfile: _fitnessProfile(currentWeightKg: null),
        );
        profileRepos.profile.ownerUserId = _ownerA;
        profileRepos.fitness.ownerUserId = _ownerA;
        final weightRepos = WeightRepositories(
          records: _FakeWeightRecords(latest: null),
          goals: _FakeWeightGoals(),
          authenticatedUserId: () => _ownerA,
        );
        final dashboardRepo = HomeDashboardRepository(
          currentUserId: () => _ownerA,
          steps: stepsRepo,
          weight: weightRepos,
          clock: _today,
        );
        addTearDown(dashboardRepo.dispose);

        await tester.pumpWidget(
          _wrapHome(
            dashboardRepo: dashboardRepo,
            stepsRepo: stepsRepo,
            profileRepos: profileRepos,
            weightRepos: weightRepos,
          ),
        );
        await tester.pumpAndSettle();

        expect(
          _textOf(tester, const Key('home_overview_steps_estimate')),
          'Est. 0 km · ~0 kcal',
        );

        stepsRepo.records.clear();
        await tester.tap(find.byKey(const Key('home_dashboard_refresh')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('home_overview_steps_estimate')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'updates estimate on live step events without reloading profile repositories',
      (tester) async {
        final recordTime = DateTime.utc(2026, 12, 29, 8);
        final stepsRepo = FakeDailyStepsRepository()
          ..records[formatStepsDate(_today())] = _stepRecord(
            8000,
            source: StepRecordingSource.device,
            updatedAt: recordTime,
          );
        final profileRepos = FakeProfileRepositories(
          existingProfile: _personalProfile(heightCm: 170),
          existingFitnessProfile: _fitnessProfile(currentWeightKg: 70),
        );
        profileRepos.profile.ownerUserId = _ownerA;
        profileRepos.fitness.ownerUserId = _ownerA;
        final weightRepos = WeightRepositories(
          records: _FakeWeightRecords(latest: _weightRecord(70)),
          goals: _FakeWeightGoals(),
          authenticatedUserId: () => _ownerA,
        );
        final dashboardRepo = HomeDashboardRepository(
          currentUserId: () => _ownerA,
          steps: stepsRepo,
          weight: weightRepos,
          clock: _today,
        );
        final tracker = _FakeTracker(
          AutomaticStepTrackingSnapshot(
            ownerUserId: _ownerA,
            activeDate: stepsCalendarDate(_today()),
            initialized: true,
            isEnabled: true,
            isListening: true,
            permissionState: StepPermissionState.granted,
            status: StepTrackingStatus.listening,
            todaySteps: 8000,
            checkpointUpdatedAt: recordTime,
          ),
        );
        addTearDown(() {
          tracker.dispose();
          dashboardRepo.dispose();
        });

        await tester.pumpWidget(
          _wrapHome(
            dashboardRepo: dashboardRepo,
            stepsRepo: stepsRepo,
            profileRepos: profileRepos,
            weightRepos: weightRepos,
            tracker: tracker,
          ),
        );
        await tester.pumpAndSettle();

        final profileCallsBefore = profileRepos.profile.loadCalls;
        final fitnessCallsBefore = profileRepos.fitness.loadCalls;

        tracker.emit(
          AutomaticStepTrackingSnapshot(
            ownerUserId: _ownerA,
            activeDate: stepsCalendarDate(_today()),
            initialized: true,
            isEnabled: true,
            isListening: true,
            permissionState: StepPermissionState.granted,
            status: StepTrackingStatus.listening,
            todaySteps: 10000,
            checkpointUpdatedAt: recordTime.add(const Duration(minutes: 1)),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          _textOf(tester, const Key('home_overview_steps_estimate')),
          'Est. 7.04 km · ~246 kcal',
        );
        expect(profileRepos.profile.loadCalls, profileCallsBefore);
        expect(profileRepos.fitness.loadCalls, fitnessCallsBefore);
      },
    );

    testWidgets(
      'prevents stale account estimates from showing during account switch',
      (tester) async {
        final ownerStream = StreamController<String?>.broadcast();
        addTearDown(ownerStream.close);
        var currentOwner = _ownerA;
        final stepsRepo = FakeDailyStepsRepository()
          ..records[formatStepsDate(_today())] = _stepRecord(
            8000,
            owner: _ownerA,
          );
        final profileRepos = FakeProfileRepositories(
          existingProfile: _personalProfile(owner: _ownerA, heightCm: 170),
          existingFitnessProfile: _fitnessProfile(
            owner: _ownerA,
            currentWeightKg: 70,
          ),
        );
        profileRepos.profile.ownerUserId = _ownerA;
        profileRepos.fitness.ownerUserId = _ownerA;
        final weightRecords = _FakeWeightRecords(
          latest: _weightRecord(70, owner: _ownerA),
        );
        final weightRepos = WeightRepositories(
          records: weightRecords,
          goals: _FakeWeightGoals(),
          authenticatedUserId: () => currentOwner,
        );
        final dashboardRepo = HomeDashboardRepository(
          currentUserId: () => currentOwner,
          authenticatedUserChanges: ownerStream.stream,
          steps: stepsRepo,
          weight: weightRepos,
          clock: _today,
        );
        addTearDown(dashboardRepo.dispose);

        await tester.pumpWidget(
          _wrapHome(
            dashboardRepo: dashboardRepo,
            stepsRepo: stepsRepo,
            profileRepos: profileRepos,
            weightRepos: weightRepos,
          ),
        );
        await tester.pumpAndSettle();
        expect(
          _textOf(tester, const Key('home_overview_steps_estimate')),
          'Est. 5.63 km · ~197 kcal',
        );

        final gateB = Completer<void>();
        currentOwner = _ownerB;
        profileRepos.profile.ownerUserId = _ownerB;
        profileRepos.profile.existingProfile = _personalProfile(
          owner: _ownerB,
          heightCm: 180,
          unit: MeasurementSystem.imperial,
        );
        profileRepos.fitness.ownerUserId = _ownerB;
        profileRepos.fitness.existingProfile = _fitnessProfile(
          owner: _ownerB,
          currentWeightKg: 90,
        );
        weightRecords.latest = _weightRecord(90, owner: _ownerB);
        weightRecords.gate = gateB;
        stepsRepo.records[formatStepsDate(_today())] = _stepRecord(
          4000,
          owner: _ownerB,
        );

        ownerStream.add(_ownerB);
        // Advance zero time so the async broadcast stream delivers before rendering.
        await tester.pump(Duration.zero);
        expect(find.text('Est. 5.63 km · ~197 kcal'), findsNothing);

        gateB.complete();
        await tester.pumpAndSettle();
        expect(
          _textOf(tester, const Key('home_overview_steps_estimate')),
          'Est. 1.85 mi · ~134 kcal',
        );
      },
    );

    testWidgets(
      'ignores delayed profile and weight responses from previous account after switch',
      (tester) async {
        final ownerStream = StreamController<String?>.broadcast();
        addTearDown(ownerStream.close);
        var currentOwner = _ownerA;
        final stepsRepo = FakeDailyStepsRepository()
          ..records[formatStepsDate(_today())] = _stepRecord(
            8000,
            owner: _ownerA,
          );
        final profileRepos = FakeProfileRepositories(
          existingProfile: _personalProfile(owner: _ownerA, heightCm: 170),
          existingFitnessProfile: _fitnessProfile(
            owner: _ownerA,
            currentWeightKg: 70,
          ),
        );
        final ownerAProfileGate =
            Completer<ProfileDataResult<PersonalProfile?>>();
        final gatedProfileRepo = _GatedProfileRepository(
          ownerUserId: _ownerA,
          onLoad: () => ownerAProfileGate.future,
        );
        profileRepos.fitness.ownerUserId = _ownerA;
        final profileBundle = ProfileDataRepositories(
          profile: gatedProfileRepo,
          fitnessProfile: profileRepos.fitness,
          fitnessTargets: profileRepos.targets,
        );
        final ownerAWeightGate = Completer<void>();
        final weightRecords = _FakeWeightRecords(
          latest: _weightRecord(70, owner: _ownerA),
        )..gate = ownerAWeightGate;
        final weightRepos = WeightRepositories(
          records: weightRecords,
          goals: _FakeWeightGoals(),
          authenticatedUserId: () => currentOwner,
        );
        final dashboardRepo = HomeDashboardRepository(
          currentUserId: () => currentOwner,
          authenticatedUserChanges: ownerStream.stream,
          steps: stepsRepo,
          weight: weightRepos,
          clock: _today,
        );
        addTearDown(dashboardRepo.dispose);

        await tester.pumpWidget(
          _wrapHome(
            dashboardRepo: dashboardRepo,
            stepsRepo: stepsRepo,
            profileBundle: profileBundle,
            weightRepos: weightRepos,
          ),
        );
        await tester.pump(Duration.zero);

        // Switch to account B before account A's profile and weight complete.
        currentOwner = _ownerB;
        gatedProfileRepo
          ..ownerUserId = _ownerB
          ..onLoad = () async => ProfileDataSuccess(
            _personalProfile(
              owner: _ownerB,
              heightCm: 180,
              unit: MeasurementSystem.imperial,
            ),
          );
        profileRepos.fitness
          ..ownerUserId = _ownerB
          ..existingProfile = _fitnessProfile(
            owner: _ownerB,
            currentWeightKg: 90,
          );
        weightRecords
          ..gate = null
          ..latest = _weightRecord(90, owner: _ownerB);
        stepsRepo.records[formatStepsDate(_today())] = _stepRecord(
          4000,
          owner: _ownerB,
        );

        ownerStream.add(_ownerB);
        await tester.pumpAndSettle();

        expect(
          _textOf(tester, const Key('home_overview_steps_estimate')),
          'Est. 1.85 mi · ~134 kcal',
        );

        // Completing account A's stale profile and weight requests must not overwrite account B.
        ownerAProfileGate.complete(
          ProfileDataSuccess(_personalProfile(owner: _ownerA, heightCm: 170)),
        );
        ownerAWeightGate.complete();
        await tester.pumpAndSettle();

        expect(
          _textOf(tester, const Key('home_overview_steps_estimate')),
          'Est. 1.85 mi · ~134 kcal',
        );
        expect(find.text('Est. 5.63 km · ~197 kcal'), findsNothing);
      },
    );

    testWidgets('clears account estimates immediately on sign-out', (
      tester,
    ) async {
      final authRepo = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
        initialUserId: _ownerA,
      );
      final sessionController = AuthSessionController(authRepo);
      await sessionController.start();
      addTearDown(() async {
        sessionController.dispose();
        await authRepo.changes.close();
      });

      final stepsRepo = FakeDailyStepsRepository()
        ..records[formatStepsDate(_today())] = _stepRecord(
          8000,
          owner: _ownerA,
        );
      final profileRepos = FakeProfileRepositories(
        existingProfile: _personalProfile(owner: _ownerA, heightCm: 170),
        existingFitnessProfile: _fitnessProfile(
          owner: _ownerA,
          currentWeightKg: 70,
        ),
      );
      profileRepos.profile.ownerUserId = _ownerA;
      profileRepos.fitness.ownerUserId = _ownerA;
      final weightRepos = WeightRepositories(
        records: _FakeWeightRecords(latest: _weightRecord(70, owner: _ownerA)),
        goals: _FakeWeightGoals(),
        authenticatedUserId: () => authRepo.currentUserId,
      );
      final dashboardRepo = HomeDashboardRepository(
        currentUserId: () => authRepo.currentUserId,
        steps: stepsRepo,
        weight: weightRepos,
        clock: _today,
      );
      addTearDown(dashboardRepo.dispose);

      await tester.pumpWidget(
        _wrapHome(
          dashboardRepo: dashboardRepo,
          stepsRepo: stepsRepo,
          profileRepos: profileRepos,
          weightRepos: weightRepos,
          sessionController: sessionController,
        ),
      );
      await tester.pumpAndSettle();
      expect(
        _textOf(tester, const Key('home_overview_steps_estimate')),
        'Est. 5.63 km · ~197 kcal',
      );

      authRepo.emitSession(AuthSessionStatus.unauthenticated, userId: null);
      await tester.pump(Duration.zero);

      expect(find.text('Est. 5.63 km · ~197 kcal'), findsNothing);
      expect(
        find.byKey(const Key('home_overview_steps_estimate')),
        findsNothing,
      );
    });

    testWidgets(
      'applies live step updates cleanly for the new account after switching',
      (tester) async {
        final ownerStream = StreamController<String?>.broadcast();
        addTearDown(ownerStream.close);
        var currentOwner = _ownerA;
        final recordTime = DateTime.utc(2026, 12, 29, 8);
        final stepsRepo = FakeDailyStepsRepository()
          ..records[formatStepsDate(_today())] = _stepRecord(
            8000,
            owner: _ownerA,
            source: StepRecordingSource.device,
            updatedAt: recordTime,
          );
        final profileRepos = FakeProfileRepositories(
          existingProfile: _personalProfile(owner: _ownerA, heightCm: 170),
          existingFitnessProfile: _fitnessProfile(
            owner: _ownerA,
            currentWeightKg: 70,
          ),
        );
        profileRepos.profile.ownerUserId = _ownerA;
        profileRepos.fitness.ownerUserId = _ownerA;
        final weightRecords = _FakeWeightRecords(
          latest: _weightRecord(70, owner: _ownerA),
        );
        final weightRepos = WeightRepositories(
          records: weightRecords,
          goals: _FakeWeightGoals(),
          authenticatedUserId: () => currentOwner,
        );
        final dashboardRepo = HomeDashboardRepository(
          currentUserId: () => currentOwner,
          authenticatedUserChanges: ownerStream.stream,
          steps: stepsRepo,
          weight: weightRepos,
          clock: _today,
        );
        addTearDown(dashboardRepo.dispose);

        final tracker = _FakeTracker(
          AutomaticStepTrackingSnapshot(
            ownerUserId: _ownerA,
            activeDate: stepsCalendarDate(_today()),
            initialized: true,
            isEnabled: true,
            isListening: true,
            permissionState: StepPermissionState.granted,
            status: StepTrackingStatus.listening,
            todaySteps: 8000,
            checkpointUpdatedAt: recordTime,
          ),
        );
        addTearDown(tracker.dispose);

        await tester.pumpWidget(
          _wrapHome(
            dashboardRepo: dashboardRepo,
            stepsRepo: stepsRepo,
            profileRepos: profileRepos,
            weightRepos: weightRepos,
            tracker: tracker,
          ),
        );
        await tester.pumpAndSettle();
        expect(
          _textOf(tester, const Key('home_overview_steps_estimate')),
          'Est. 5.63 km · ~197 kcal',
        );

        // Switch to account B.
        currentOwner = _ownerB;
        profileRepos.profile.ownerUserId = _ownerB;
        profileRepos.profile.existingProfile = _personalProfile(
          owner: _ownerB,
          heightCm: 180,
          unit: MeasurementSystem.imperial,
        );
        profileRepos.fitness.ownerUserId = _ownerB;
        profileRepos.fitness.existingProfile = _fitnessProfile(
          owner: _ownerB,
          currentWeightKg: 90,
        );
        weightRecords.latest = _weightRecord(90, owner: _ownerB);
        stepsRepo.records[formatStepsDate(_today())] = _stepRecord(
          4000,
          owner: _ownerB,
          source: StepRecordingSource.device,
          updatedAt: recordTime,
        );
        ownerStream.add(_ownerB);
        await tester.pumpAndSettle();

        expect(
          _textOf(tester, const Key('home_overview_steps_estimate')),
          'Est. 1.85 mi · ~134 kcal',
        );

        // Stale live snapshot from account A must be ignored.
        tracker.emit(
          AutomaticStepTrackingSnapshot(
            ownerUserId: _ownerA,
            activeDate: stepsCalendarDate(_today()),
            initialized: true,
            isEnabled: true,
            isListening: true,
            permissionState: StepPermissionState.granted,
            status: StepTrackingStatus.listening,
            todaySteps: 12000,
            checkpointUpdatedAt: recordTime.add(const Duration(minutes: 1)),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          _textOf(tester, const Key('home_overview_steps_estimate')),
          'Est. 1.85 mi · ~134 kcal',
        );

        // Live step update for account B recalculates using account B's height, weight, and unit.
        // 6,000 * (180 * 0.00414) / 1000 = 4.4712 km = 2.78 mi; 90 * 4.4712 * 0.50 = 201 kcal.
        tracker.emit(
          AutomaticStepTrackingSnapshot(
            ownerUserId: _ownerB,
            activeDate: stepsCalendarDate(_today()),
            initialized: true,
            isEnabled: true,
            isListening: true,
            permissionState: StepPermissionState.granted,
            status: StepTrackingStatus.listening,
            todaySteps: 6000,
            checkpointUpdatedAt: recordTime.add(const Duration(minutes: 2)),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          _textOf(tester, const Key('home_overview_steps_estimate')),
          'Est. 2.78 mi · ~201 kcal',
        );
      },
    );

    testWidgets(
      'renders cleanly without overflow at 320px width and 2.0 text scale',
      (tester) async {
        tester.view.physicalSize = const Size(320, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final stepsRepo = FakeDailyStepsRepository()
          ..goal = _goal(10000)
          ..records[formatStepsDate(_today())] = _stepRecord(8000);
        final profileRepos = FakeProfileRepositories(
          existingProfile: _personalProfile(heightCm: 170),
          existingFitnessProfile: _fitnessProfile(currentWeightKg: 70),
        );
        profileRepos.profile.ownerUserId = _ownerA;
        profileRepos.fitness.ownerUserId = _ownerA;
        final weightRepos = WeightRepositories(
          records: _FakeWeightRecords(latest: _weightRecord(70)),
          goals: _FakeWeightGoals(),
          authenticatedUserId: () => _ownerA,
        );
        final dashboardRepo = HomeDashboardRepository(
          currentUserId: () => _ownerA,
          steps: stepsRepo,
          weight: weightRepos,
          clock: _today,
        );
        addTearDown(dashboardRepo.dispose);

        await tester.pumpWidget(
          _wrapHome(
            dashboardRepo: dashboardRepo,
            stepsRepo: stepsRepo,
            profileRepos: profileRepos,
            weightRepos: weightRepos,
            textScale: 2.0,
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(
          _textOf(tester, const Key('home_overview_steps_estimate')),
          'Est. 5.63 km · ~197 kcal',
        );
      },
    );

    testWidgets(
      'retains previously loaded profile metrics on transient failures, updates on success, clears on authoritative empty, and isolates owners',
      (tester) async {
        var activeOwner = _ownerA;
        final stepsRepo = FakeDailyStepsRepository()
          ..goal = _goal(10000)
          ..records[formatStepsDate(_today())] = _stepRecord(8000);
        final profileRepos = FakeProfileRepositories(
          existingProfile: _personalProfile(
            heightCm: 170,
            unit: MeasurementSystem.imperial,
          ),
          existingFitnessProfile: _fitnessProfile(currentWeightKg: 70),
        );
        profileRepos.profile.ownerUserId = _ownerA;
        profileRepos.fitness.ownerUserId = _ownerA;
        final weightRepos = WeightRepositories(
          records: _FakeWeightRecords(latest: null),
          goals: _FakeWeightGoals(),
          authenticatedUserId: () => activeOwner,
        );
        final dashboardRepo = HomeDashboardRepository(
          currentUserId: () => activeOwner,
          steps: stepsRepo,
          weight: weightRepos,
          clock: _today,
        );
        addTearDown(dashboardRepo.dispose);
        final authRepo = FakeAuthRepository(
          initialStatus: AuthSessionStatus.authenticated,
          initialUserId: _ownerA,
        );
        final session = AuthSessionController(authRepo);
        await session.start();
        addTearDown(() async {
          session.dispose();
          await authRepo.changes.close();
        });

        await tester.pumpWidget(
          _wrapHome(
            dashboardRepo: dashboardRepo,
            stepsRepo: stepsRepo,
            profileRepos: profileRepos,
            weightRepos: weightRepos,
            sessionController: session,
          ),
        );
        await tester.pumpAndSettle();

        expect(
          _textOf(tester, const Key('home_overview_steps_estimate')),
          'Est. 3.50 mi · ~197 kcal',
        );

        // Background + resume with transient failures preserves prior height, weight, and imperial unit.
        profileRepos.profile.loadOverride = const ProfileDataFailure(
          ProfileFailureKind.unavailable,
        );
        profileRepos.fitness.loadOverride = const ProfileDataFailure(
          ProfileFailureKind.unexpected,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.paused,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();

        expect(
          _textOf(tester, const Key('home_overview_steps_estimate')),
          'Est. 3.50 mi · ~197 kcal',
        );

        // Authoritative success replaces preserved metrics.
        profileRepos.profile
          ..loadOverride = null
          ..existingProfile = _personalProfile(
            heightCm: 170,
            unit: MeasurementSystem.metric,
          );
        profileRepos.fitness
          ..loadOverride = null
          ..existingProfile = _fitnessProfile(currentWeightKg: 80);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.paused,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();

        expect(
          _textOf(tester, const Key('home_overview_steps_estimate')),
          'Est. 5.63 km · ~225 kcal',
        );

        // Authoritative empty clears weight calories and reverts to average-stride metric distance.
        profileRepos.profile.existingProfile = null;
        profileRepos.fitness.existingProfile = null;
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.paused,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();

        expect(
          _textOf(tester, const Key('home_overview_steps_estimate')),
          'Est. 5.76 km',
        );

        // Explicit sign-out clears all account metrics.
        authRepo.emitSession(AuthSessionStatus.unauthenticated, userId: null);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('home_overview_steps_estimate')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'preserves previously loaded profile metrics when auth stream enters unavailable with retained userId',
      (tester) async {
        final stepsRepo = FakeDailyStepsRepository()
          ..goal = _goal(10000)
          ..records[formatStepsDate(_today())] = _stepRecord(8000);
        final profileRepos = FakeProfileRepositories(
          existingProfile: _personalProfile(
            heightCm: 170,
            unit: MeasurementSystem.imperial,
          ),
          existingFitnessProfile: _fitnessProfile(currentWeightKg: 70),
        );
        profileRepos.profile.ownerUserId = _ownerA;
        profileRepos.fitness.ownerUserId = _ownerA;
        final weightRepos = WeightRepositories(
          records: _FakeWeightRecords(latest: null),
          goals: _FakeWeightGoals(),
          authenticatedUserId: () => _ownerA,
        );
        final dashboardRepo = HomeDashboardRepository(
          currentUserId: () => _ownerA,
          steps: stepsRepo,
          weight: weightRepos,
          clock: _today,
        );
        addTearDown(dashboardRepo.dispose);
        final authRepo = FakeAuthRepository(
          initialStatus: AuthSessionStatus.authenticated,
          initialUserId: _ownerA,
        );
        final session = AuthSessionController(authRepo);
        await session.start();
        addTearDown(() async {
          session.dispose();
          await authRepo.changes.close();
        });

        await tester.pumpWidget(
          _wrapHome(
            dashboardRepo: dashboardRepo,
            stepsRepo: stepsRepo,
            profileRepos: profileRepos,
            weightRepos: weightRepos,
            sessionController: session,
          ),
        );
        await tester.pumpAndSettle();
        expect(
          _textOf(tester, const Key('home_overview_steps_estimate')),
          'Est. 3.50 mi · ~197 kcal',
        );

        // Transient auth stream error while offline must keep retained metrics.
        authRepo.changes.addError(StateError('offline auth stream'));
        await tester.pumpAndSettle();
        expect(session.status, AuthSessionStatus.unavailable);
        expect(
          _textOf(tester, const Key('home_overview_steps_estimate')),
          'Est. 3.50 mi · ~197 kcal',
        );
      },
    );
  });
}

class _GatedProfileRepository implements ProfileRepository {
  _GatedProfileRepository({required this.ownerUserId, required this.onLoad});

  String? ownerUserId;
  Future<ProfileDataResult<PersonalProfile?>> Function() onLoad;

  @override
  String? get currentUserId => ownerUserId;

  @override
  Future<ProfileDataResult<PersonalProfile?>> loadCurrentProfile() => onLoad();

  @override
  Future<ProfileDataResult<PersonalProfile>> saveProfile(
    PersonalProfile profile,
  ) => throw UnimplementedError();
}
