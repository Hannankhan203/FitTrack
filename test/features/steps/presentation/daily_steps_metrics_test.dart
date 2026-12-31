import 'dart:async';

import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/auth/presentation/auth_repository_scope.dart';
import 'package:fittrack/features/profile/domain/fitness_profile.dart';
import 'package:fittrack/features/profile/domain/personal_profile.dart';
import 'package:fittrack/features/profile/domain/profile_data_repositories.dart';
import 'package:fittrack/features/profile/domain/profile_data_result.dart';
import 'package:fittrack/features/profile/domain/profile_repository.dart';
import 'package:fittrack/features/profile/domain/profile_values.dart';
import 'package:fittrack/features/profile/presentation/profile_repository_scope.dart';
import 'package:fittrack/features/steps/domain/daily_step_activity.dart';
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
import '../support/fake_daily_steps_repository.dart';

const _ownerA = '123e4567-e89b-42d3-a456-426614174000';
const _ownerB = '123e4567-e89b-42d3-a456-426614174001';

DateTime _today() {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
}

DailyStepRecord _stepRecord({
  required int count,
  String owner = _ownerA,
  StepRecordingSource source = StepRecordingSource.manual,
  String id = '123e4567-e89b-42d3-a456-426614174110',
  DateTime? updatedAt,
}) {
  final ts = (updatedAt ?? DateTime.utc(2026, 12, 29, 8)).toUtc();
  return DailyStepRecord(
    id: id,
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

WeightRecord _weightRecord(
  double kg, {
  String owner = _ownerA,
  String id = '123e4567-e89b-42d3-a456-426614174130',
}) => WeightRecord(
  id: id,
  ownerUserId: owner,
  weightKg: kg,
  measuredOn: stepsCalendarDate(_today()),
  createdAt: DateTime.utc(2026, 12, 29, 7),
  updatedAt: DateTime.utc(2026, 12, 29, 7),
);

class _FakeWeightRecords implements WeightRecordRepository {
  _FakeWeightRecords({this.latest});

  WeightRecord? latest;
  int getLatestCalls = 0;
  Completer<void>? latestGate;
  WeightFailureKind? failure;

  @override
  Future<WeightResult<WeightRecord?>> getLatest() async {
    getLatestCalls++;
    await latestGate?.future;
    if (failure case final kind?) return WeightFailure(kind);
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

  @override
  DailyStepActivity? get currentActivity => null;

  @override
  Map<DateTime, int> get pendingLocalStepsByDate => const <DateTime, int>{};

  @override
  Future<DailyStepActivity?> loadActivityForDate(DateTime calendarDate) async =>
      null;

  void emit(AutomaticStepTrackingSnapshot next) {
    _snapshot = next;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

WeightRepositories _weightRepos(
  _FakeWeightRecords records, {
  String? Function()? currentUserId,
}) => WeightRepositories(
  records: records,
  goals: _FakeWeightGoals(),
  authenticatedUserId: currentUserId,
);

Widget _wrapPage({
  required FakeDailyStepsRepository stepsRepo,
  FakeProfileRepositories? profileRepos,
  ProfileDataRepositories? profileBundle,
  WeightRepositories? weightRepos,
  AuthSessionController? sessionController,
  AutomaticStepTrackerController? tracker,
  double textScale = 1.0,
}) {
  Widget page = const DailyStepsPage();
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
  page = ProfileRepositoryScope(
    repositories: profileBundle ?? profileRepos?.bundle,
    child: WeightRepositoryScope(
      repositories: weightRepos,
      child: DailyStepsRepositoryScope(repository: stepsRepo, child: page),
    ),
  );
  return FitTrackMotionScope(
    config: const FitTrackMotionConfig(reducedMotion: true),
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
  );
}

String? _textOf(WidgetTester tester, Key key) =>
    tester.widget<Text>(find.byKey(key)).data;

void main() {
  group('DailyStepsPage walking metrics', () {
    testWidgets(
      'displays estimated distance and active calories from valid height and latest weight record',
      (tester) async {
        final stepsRepo = FakeDailyStepsRepository()
          ..goal = _goal(10000)
          ..records[formatStepsDate(_today())] = _stepRecord(count: 8000);
        final profileRepos = FakeProfileRepositories(
          existingProfile: _personalProfile(heightCm: 170),
          existingFitnessProfile: _fitnessProfile(currentWeightKg: 80),
        );
        profileRepos.profile.ownerUserId = _ownerA;
        profileRepos.fitness.ownerUserId = _ownerA;
        // Latest WeightRecord (70 kg) takes precedence over FitnessProfile (80 kg).
        final weightRecords = _FakeWeightRecords(latest: _weightRecord(70));

        await tester.pumpWidget(
          _wrapPage(
            stepsRepo: stepsRepo,
            profileRepos: profileRepos,
            weightRepos: _weightRepos(
              weightRecords,
              currentUserId: () => _ownerA,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 8,000 * (170 * 0.00414) = 5.6304 km; 70 * 5.6304 * 0.50 = 197.064 kcal.
        expect(_textOf(tester, const Key('daily_steps_count')), '8,000');
        expect(
          _textOf(tester, const Key('daily_steps_estimated_distance')),
          '5.63 km',
        );
        expect(
          _textOf(tester, const Key('daily_steps_estimated_calories')),
          '197 kcal',
        );
        expect(_textOf(tester, const Key('daily_steps_estimate_note')), 'Est.');
      },
    );

    testWidgets(
      'uses average-stride fallback and notes it when profile height is missing',
      (tester) async {
        final stepsRepo = FakeDailyStepsRepository()
          ..records[formatStepsDate(_today())] = _stepRecord(count: 5000);
        final profileRepos = FakeProfileRepositories(
          existingProfile: _personalProfile(heightCm: null),
          existingFitnessProfile: _fitnessProfile(currentWeightKg: 70),
        );
        profileRepos.profile.ownerUserId = _ownerA;
        profileRepos.fitness.ownerUserId = _ownerA;
        final weightRecords = _FakeWeightRecords(latest: null);

        await tester.pumpWidget(
          _wrapPage(
            stepsRepo: stepsRepo,
            profileRepos: profileRepos,
            weightRepos: _weightRepos(
              weightRecords,
              currentUserId: () => _ownerA,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 5,000 * 0.72 = 3.60 km; 70 * 3.60 * 0.50 = 126 kcal (via FitnessProfile fallback).
        expect(
          _textOf(tester, const Key('daily_steps_estimated_distance')),
          '3.60 km',
        );
        expect(
          _textOf(tester, const Key('daily_steps_estimated_calories')),
          '126 kcal',
        );
        expect(
          _textOf(tester, const Key('daily_steps_estimate_note')),
          'Est. · average stride',
        );
      },
    );

    testWidgets(
      'shows Add weight to estimate when neither WeightRecord nor FitnessProfile weight exists',
      (tester) async {
        final stepsRepo = FakeDailyStepsRepository()
          ..records[formatStepsDate(_today())] = _stepRecord(count: 8000);
        final profileRepos = FakeProfileRepositories(
          existingProfile: _personalProfile(heightCm: 170),
          existingFitnessProfile: _fitnessProfile(currentWeightKg: null),
        );
        profileRepos.profile.ownerUserId = _ownerA;
        profileRepos.fitness.ownerUserId = _ownerA;
        final weightRecords = _FakeWeightRecords(latest: null);

        await tester.pumpWidget(
          _wrapPage(
            stepsRepo: stepsRepo,
            profileRepos: profileRepos,
            weightRepos: _weightRepos(
              weightRecords,
              currentUserId: () => _ownerA,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          _textOf(tester, const Key('daily_steps_estimated_distance')),
          '5.63 km',
        );
        expect(
          _textOf(tester, const Key('daily_steps_estimated_calories')),
          'Add weight to estimate',
        );
      },
    );

    testWidgets(
      'shows zero distance and zero calories for recorded zero even when weight is missing',
      (tester) async {
        final stepsRepo = FakeDailyStepsRepository()
          ..records[formatStepsDate(_today())] = _stepRecord(count: 0);
        final profileRepos = FakeProfileRepositories(
          existingProfile: _personalProfile(heightCm: 170),
          existingFitnessProfile: _fitnessProfile(currentWeightKg: null),
        );
        profileRepos.profile.ownerUserId = _ownerA;
        profileRepos.fitness.ownerUserId = _ownerA;

        await tester.pumpWidget(
          _wrapPage(stepsRepo: stepsRepo, profileRepos: profileRepos),
        );
        await tester.pumpAndSettle();

        expect(_textOf(tester, const Key('daily_steps_count')), '0');
        expect(
          _textOf(tester, const Key('daily_steps_estimated_distance')),
          '0 km',
        );
        expect(
          _textOf(tester, const Key('daily_steps_estimated_calories')),
          '0 kcal',
        );
      },
    );

    testWidgets(
      'shows unavailable metrics on an unrecorded day without duplicating Not recorded',
      (tester) async {
        final stepsRepo = FakeDailyStepsRepository();
        final profileRepos = FakeProfileRepositories(
          existingProfile: _personalProfile(heightCm: 170),
          existingFitnessProfile: _fitnessProfile(currentWeightKg: 70),
        );
        profileRepos.profile.ownerUserId = _ownerA;
        profileRepos.fitness.ownerUserId = _ownerA;

        await tester.pumpWidget(
          _wrapPage(stepsRepo: stepsRepo, profileRepos: profileRepos),
        );
        await tester.pumpAndSettle();

        expect(find.text('Not recorded'), findsOneWidget);
        expect(
          _textOf(tester, const Key('daily_steps_estimated_distance')),
          '—',
        );
        expect(
          _textOf(tester, const Key('daily_steps_estimated_calories')),
          '—',
        );
        expect(
          find.byKey(const Key('daily_steps_estimate_note')),
          findsNothing,
        );
      },
    );

    testWidgets('formats walking distance in miles for imperial preference', (
      tester,
    ) async {
      final stepsRepo = FakeDailyStepsRepository()
        ..records[formatStepsDate(_today())] = _stepRecord(count: 8000);
      final profileRepos = FakeProfileRepositories(
        existingProfile: _personalProfile(
          heightCm: 170,
          unit: MeasurementSystem.imperial,
        ),
        existingFitnessProfile: _fitnessProfile(currentWeightKg: 70),
      );
      profileRepos.profile.ownerUserId = _ownerA;
      profileRepos.fitness.ownerUserId = _ownerA;

      await tester.pumpWidget(
        _wrapPage(stepsRepo: stepsRepo, profileRepos: profileRepos),
      );
      await tester.pumpAndSettle();

      expect(
        _textOf(tester, const Key('daily_steps_estimated_distance')),
        '3.50 mi',
      );
      expect(
        _textOf(tester, const Key('daily_steps_estimated_calories')),
        '197 kcal',
      );
    });

    testWidgets(
      'recalculates estimates on automatic step updates without reloading profile or weight repos',
      (tester) async {
        final recordTime = DateTime.utc(2026, 12, 29, 8);
        final stepsRepo = FakeDailyStepsRepository()
          ..records[formatStepsDate(_today())] = _stepRecord(
            count: 8000,
            source: StepRecordingSource.device,
            updatedAt: recordTime,
          );
        final profileRepos = FakeProfileRepositories(
          existingProfile: _personalProfile(heightCm: 170),
          existingFitnessProfile: _fitnessProfile(currentWeightKg: 70),
        );
        profileRepos.profile.ownerUserId = _ownerA;
        profileRepos.fitness.ownerUserId = _ownerA;
        final weightRecords = _FakeWeightRecords(latest: _weightRecord(70));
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
          _wrapPage(
            stepsRepo: stepsRepo,
            profileRepos: profileRepos,
            weightRepos: _weightRepos(
              weightRecords,
              currentUserId: () => _ownerA,
            ),
            tracker: tracker,
          ),
        );
        await tester.pumpAndSettle();

        final profileCallsBefore = profileRepos.profile.loadCalls;
        final fitnessCallsBefore = profileRepos.fitness.loadCalls;
        final weightCallsBefore = weightRecords.getLatestCalls;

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
            checkpointUpdatedAt: recordTime.add(const Duration(minutes: 2)),
          ),
        );
        await tester.pumpAndSettle();

        expect(_textOf(tester, const Key('daily_steps_count')), '10,000');
        expect(
          _textOf(tester, const Key('daily_steps_estimated_distance')),
          '7.04 km',
        );
        expect(
          _textOf(tester, const Key('daily_steps_estimated_calories')),
          '246 kcal',
        );
        expect(profileRepos.profile.loadCalls, profileCallsBefore);
        expect(profileRepos.fitness.loadCalls, fitnessCallsBefore);
        expect(weightRecords.getLatestCalls, weightCallsBefore);
      },
    );

    testWidgets('recalculates estimates immediately after manual step edit', (
      tester,
    ) async {
      final stepsRepo = FakeDailyStepsRepository()
        ..records[formatStepsDate(_today())] = _stepRecord(count: 8000);
      final profileRepos = FakeProfileRepositories(
        existingProfile: _personalProfile(heightCm: 170),
        existingFitnessProfile: _fitnessProfile(currentWeightKg: 70),
      );
      profileRepos.profile.ownerUserId = _ownerA;
      profileRepos.fitness.ownerUserId = _ownerA;

      await tester.pumpWidget(
        _wrapPage(stepsRepo: stepsRepo, profileRepos: profileRepos),
      );
      await tester.pumpAndSettle();
      expect(
        _textOf(tester, const Key('daily_steps_estimated_distance')),
        '5.63 km',
      );

      await tester.ensureVisible(find.byKey(const Key('record_daily_steps')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('record_daily_steps')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('step_count_field')), '5000');
      await tester.tap(find.byKey(const Key('save_step_record')));
      await tester.pumpAndSettle();

      // 5,000 * 0.7038 = 3.519 km -> 3.52 km; 70 * 3.519 * 0.50 = 123.165 -> 123 kcal.
      expect(_textOf(tester, const Key('daily_steps_count')), '5,000');
      expect(
        _textOf(tester, const Key('daily_steps_estimated_distance')),
        '3.52 km',
      );
      expect(
        _textOf(tester, const Key('daily_steps_estimated_calories')),
        '123 kcal',
      );
    });

    testWidgets('removes stale estimates after manual deletion from history', (
      tester,
    ) async {
      final record = _stepRecord(count: 8000);
      final stepsRepo = FakeDailyStepsRepository()
        ..records[formatStepsDate(_today())] = record;
      final profileRepos = FakeProfileRepositories(
        existingProfile: _personalProfile(heightCm: 170),
        existingFitnessProfile: _fitnessProfile(currentWeightKg: 70),
      );
      profileRepos.profile.ownerUserId = _ownerA;
      profileRepos.fitness.ownerUserId = _ownerA;

      await tester.pumpWidget(
        _wrapPage(stepsRepo: stepsRepo, profileRepos: profileRepos),
      );
      await tester.pumpAndSettle();
      expect(
        _textOf(tester, const Key('daily_steps_estimated_distance')),
        '5.63 km',
      );

      await tester.ensureVisible(find.byKey(const Key('open_step_history')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('open_step_history')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('step_history_record_${record.id}')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('delete_step_history_record')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(find.text('Not recorded'), findsOneWidget);
      expect(_textOf(tester, const Key('daily_steps_estimated_distance')), '—');
      expect(_textOf(tester, const Key('daily_steps_estimated_calories')), '—');
    });

    testWidgets('clears previous account estimates on account switch', (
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
          count: 8000,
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
      String? currentOwner = _ownerA;

      await tester.pumpWidget(
        _wrapPage(
          stepsRepo: stepsRepo,
          profileRepos: profileRepos,
          weightRepos: _weightRepos(
            weightRecords,
            currentUserId: () => currentOwner,
          ),
          sessionController: sessionController,
        ),
      );
      await tester.pumpAndSettle();
      expect(
        _textOf(tester, const Key('daily_steps_estimated_distance')),
        '5.63 km',
      );

      // Gate account B's weight read so we verify account A's values never linger.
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
      weightRecords.latestGate = gateB;
      stepsRepo.records[formatStepsDate(_today())] = _stepRecord(
        count: 4000,
        owner: _ownerB,
      );

      authRepo.emitSession(AuthSessionStatus.authenticated, userId: _ownerB);
      // Advance zero time so the async broadcast auth stream delivers before the frame renders.
      await tester.pump(Duration.zero);
      expect(find.text('5.63 km'), findsNothing);
      expect(find.text('197 kcal'), findsNothing);

      gateB.complete();
      await tester.pumpAndSettle();
      // 4,000 * (180 * 0.00414) / 1000 = 2.9808 km = 1.85 mi; 90 * 2.9808 * 0.50 = 134 kcal.
      expect(
        _textOf(tester, const Key('daily_steps_estimated_distance')),
        '1.85 mi',
      );
      expect(
        _textOf(tester, const Key('daily_steps_estimated_calories')),
        '134 kcal',
      );
    });

    testWidgets(
      'ignores delayed profile response from previous account after switch',
      (tester) async {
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
            count: 8000,
            owner: _ownerA,
          );
        final profileRepos = FakeProfileRepositories(
          existingProfile: _personalProfile(owner: _ownerA, heightCm: 170),
          existingFitnessProfile: _fitnessProfile(
            owner: _ownerA,
            currentWeightKg: 70,
          ),
        );
        final ownerAGate = Completer<ProfileDataResult<PersonalProfile?>>();
        final gatedProfileRepo = _GatedProfileRepository(
          ownerUserId: _ownerA,
          onLoad: () => ownerAGate.future,
        );
        profileRepos.fitness.ownerUserId = _ownerA;
        final bundle = ProfileDataRepositories(
          profile: gatedProfileRepo,
          fitnessProfile: profileRepos.fitness,
          fitnessTargets: profileRepos.targets,
        );

        await tester.pumpWidget(
          _wrapPage(
            stepsRepo: stepsRepo,
            profileBundle: bundle,
            sessionController: sessionController,
          ),
        );
        // Pump once so account A starts loading its delayed profile request.
        await tester.pump(Duration.zero);

        // Switch to account B before account A's profile response arrives.
        stepsRepo.records[formatStepsDate(_today())] = _stepRecord(
          count: 4000,
          owner: _ownerB,
        );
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

        authRepo.emitSession(AuthSessionStatus.authenticated, userId: _ownerB);
        await tester.pumpAndSettle();

        expect(
          _textOf(tester, const Key('daily_steps_estimated_distance')),
          '1.85 mi',
        );
        expect(
          _textOf(tester, const Key('daily_steps_estimated_calories')),
          '134 kcal',
        );

        // Completing account A's stale profile response must not overwrite account B.
        ownerAGate.complete(
          ProfileDataSuccess(_personalProfile(owner: _ownerA, heightCm: 170)),
        );
        await tester.pumpAndSettle();

        expect(
          _textOf(tester, const Key('daily_steps_estimated_distance')),
          '1.85 mi',
        );
        expect(
          _textOf(tester, const Key('daily_steps_estimated_calories')),
          '134 kcal',
        );
        expect(find.text('5.63 km'), findsNothing);
        expect(find.text('197 kcal'), findsNothing);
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
          count: 8000,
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

      await tester.pumpWidget(
        _wrapPage(
          stepsRepo: stepsRepo,
          profileRepos: profileRepos,
          sessionController: sessionController,
        ),
      );
      await tester.pumpAndSettle();
      expect(
        _textOf(tester, const Key('daily_steps_estimated_distance')),
        '5.63 km',
      );
      expect(
        _textOf(tester, const Key('daily_steps_estimated_calories')),
        '197 kcal',
      );

      authRepo.emitSession(AuthSessionStatus.unauthenticated, userId: null);
      await tester.pump(Duration.zero);

      expect(find.text('5.63 km'), findsNothing);
      expect(find.text('197 kcal'), findsNothing);
      expect(
        find.text('Sign in again to view your daily steps.'),
        findsOneWidget,
      );
    });

    testWidgets(
      'renders cleanly without overflow at 320px width and 2.0 text scale with semantic labels',
      (tester) async {
        tester.view.physicalSize = const Size(320, 720);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final stepsRepo = FakeDailyStepsRepository()
          ..goal = _goal(10000)
          ..records[formatStepsDate(_today())] = _stepRecord(count: 8000);
        final profileRepos = FakeProfileRepositories(
          existingProfile: _personalProfile(heightCm: 170),
          existingFitnessProfile: _fitnessProfile(currentWeightKg: 70),
        );
        profileRepos.profile.ownerUserId = _ownerA;
        profileRepos.fitness.ownerUserId = _ownerA;

        await tester.pumpWidget(
          _wrapPage(
            stepsRepo: stepsRepo,
            profileRepos: profileRepos,
            textScale: 2.0,
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const Key('daily_steps_estimated_distance')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('daily_steps_estimated_calories')),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel(
            RegExp(r'Estimated walking distance: 5\.63 km'),
          ),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel(
            RegExp(r'Estimated active walking calories: 197 kcal'),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'retains previously loaded metrics on transient failures, updates on success, clears on authoritative empty/error, and isolates owners',
      (tester) async {
        final stepsRepo = FakeDailyStepsRepository()
          ..goal = _goal(10000)
          ..records[formatStepsDate(_today())] = _stepRecord(count: 8000);
        final profileRepos = FakeProfileRepositories(
          existingProfile: _personalProfile(
            heightCm: 170,
            unit: MeasurementSystem.imperial,
          ),
          existingFitnessProfile: _fitnessProfile(currentWeightKg: 80),
        );
        profileRepos.profile.ownerUserId = _ownerA;
        profileRepos.fitness.ownerUserId = _ownerA;
        final weightRecords = _FakeWeightRecords(latest: _weightRecord(70));
        final weightRepos = _weightRepos(
          weightRecords,
          currentUserId: () => profileRepos.profile.ownerUserId,
        );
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
          _wrapPage(
            stepsRepo: stepsRepo,
            profileRepos: profileRepos,
            weightRepos: weightRepos,
            sessionController: session,
          ),
        );
        await tester.pumpAndSettle();

        expect(
          _textOf(tester, const Key('daily_steps_estimated_distance')),
          '3.50 mi',
        );
        expect(
          _textOf(tester, const Key('daily_steps_estimated_calories')),
          '197 kcal',
        );

        // Transient unavailable errors on resume must preserve prior height, weight, and unit.
        profileRepos.profile.loadOverride = const ProfileDataFailure(
          ProfileFailureKind.unavailable,
        );
        profileRepos.fitness.loadOverride = const ProfileDataFailure(
          ProfileFailureKind.unexpected,
        );
        weightRecords.failure = WeightFailureKind.unavailable;
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();

        expect(
          _textOf(tester, const Key('daily_steps_estimated_distance')),
          '3.50 mi',
        );
        expect(
          _textOf(tester, const Key('daily_steps_estimated_calories')),
          '197 kcal',
        );

        // Authoritative success replaces preserved metrics with the new values.
        profileRepos.profile
          ..loadOverride = null
          ..existingProfile = _personalProfile(
            heightCm: 170,
            unit: MeasurementSystem.metric,
          );
        profileRepos.fitness
          ..loadOverride = null
          ..existingProfile = _fitnessProfile(currentWeightKg: 80);
        weightRecords
          ..failure = null
          ..latest = _weightRecord(80);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();

        expect(
          _textOf(tester, const Key('daily_steps_estimated_distance')),
          '5.63 km',
        );
        expect(
          _textOf(tester, const Key('daily_steps_estimated_calories')),
          '225 kcal',
        );

        // Authoritative empty responses fall back to average stride and missing-weight prompt.
        profileRepos.profile.existingProfile = null;
        profileRepos.fitness.existingProfile = null;
        weightRecords.latest = null;
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();

        expect(
          _textOf(tester, const Key('daily_steps_estimated_distance')),
          '5.76 km',
        );
        expect(
          _textOf(tester, const Key('daily_steps_estimated_calories')),
          'Add weight to estimate',
        );

        // Restore Owner A metrics, then verify owner switch to Owner B (even offline) never leaks Owner A's metrics.
        profileRepos.profile.existingProfile = _personalProfile(
          heightCm: 170,
          unit: MeasurementSystem.imperial,
        );
        weightRecords.latest = _weightRecord(70);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();
        expect(
          _textOf(tester, const Key('daily_steps_estimated_distance')),
          '3.50 mi',
        );
        expect(
          _textOf(tester, const Key('daily_steps_estimated_calories')),
          '197 kcal',
        );

        profileRepos.profile
          ..ownerUserId = _ownerB
          ..loadOverride = const ProfileDataFailure(
            ProfileFailureKind.unavailable,
          );
        profileRepos.fitness
          ..ownerUserId = _ownerB
          ..loadOverride = const ProfileDataFailure(
            ProfileFailureKind.unavailable,
          );
        weightRecords.failure = WeightFailureKind.unavailable;
        stepsRepo
          ..goal = _goal(10000, owner: _ownerB)
          ..records[formatStepsDate(_today())] = _stepRecord(
            count: 8000,
            owner: _ownerB,
          );
        authRepo.emitSession(AuthSessionStatus.authenticated, userId: _ownerB);
        await tester.pumpAndSettle();

        expect(
          _textOf(tester, const Key('daily_steps_estimated_distance')),
          '5.76 km',
        );
        expect(
          _textOf(tester, const Key('daily_steps_estimated_calories')),
          'Add weight to estimate',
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
