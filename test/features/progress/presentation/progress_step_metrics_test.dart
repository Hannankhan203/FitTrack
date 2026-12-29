import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/auth/domain/auth_repository.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/auth/presentation/auth_repository_scope.dart';
import 'package:fittrack/features/profile/domain/fitness_profile.dart';
import 'package:fittrack/features/profile/domain/personal_profile.dart';
import 'package:fittrack/features/profile/domain/profile_values.dart';
import 'package:fittrack/features/profile/presentation/profile_repository_scope.dart';
import 'package:fittrack/features/progress/presentation/progress_page.dart';
import 'package:fittrack/features/steps/domain/daily_step_record.dart';
import 'package:fittrack/features/steps/domain/daily_steps_repository.dart';
import 'package:fittrack/features/steps/domain/daily_steps_values.dart';
import 'package:fittrack/features/steps/domain/step_goal.dart';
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
final _fixedNow = DateTime(2026, 12, 29, 12);
final _fixedToday = DateTime.utc(2026, 12, 29);

DailyStepRecord _record(
  int daysAgo,
  int count,
  int id, {
  String owner = _ownerA,
}) {
  final date = _fixedToday.subtract(Duration(days: daysAgo));
  return DailyStepRecord(
    id: '123e4567-e89b-42d3-a456-426614174${id.toString().padLeft(3, '0')}',
    ownerUserId: owner,
    calendarDate: date,
    stepCount: count,
    source: StepRecordingSource.manual,
    createdAt: DateTime.utc(2026, 12, 29, 8),
    updatedAt: DateTime.utc(2026, 12, 29, 8),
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
  double? currentWeightKg = 70,
}) => FitnessProfile(
  userId: owner,
  preferredWeightUnit: WeightUnit.kg,
  currentWeightKg: currentWeightKg,
);

WeightRecord _weightRecord(
  double kg, {
  String owner = _ownerA,
  int daysAgo = 0,
  String id = '123e4567-e89b-42d3-a456-426614174300',
}) => WeightRecord(
  id: id,
  ownerUserId: owner,
  weightKg: kg,
  measuredOn: _fixedToday.subtract(Duration(days: daysAgo)),
  createdAt: DateTime.utc(2026, 12, 29, 7),
  updatedAt: DateTime.utc(2026, 12, 29, 7),
);

class _FakeWeightRecords implements WeightRecordRepository {
  _FakeWeightRecords({List<WeightRecord>? records})
    : records = records ?? <WeightRecord>[];

  List<WeightRecord> records;
  WeightFailureKind? historyFailure;
  WeightFailureKind? latestFailure;

  @override
  Future<WeightResult<WeightRecord?>> getLatest() async {
    if (latestFailure case final kind?) return WeightFailure(kind);
    if (records.isEmpty) return const WeightSuccess(null);
    final sorted = [...records]
      ..sort((a, b) => b.measuredOn.compareTo(a.measuredOn));
    return WeightSuccess(sorted.first);
  }

  @override
  Future<WeightResult<List<WeightRecord>>> listHistory({
    DateTime? from,
    DateTime? through,
    DateTime? beforeDate,
    String? beforeId,
    int limit = 30,
  }) async {
    if (historyFailure case final kind?) return WeightFailure(kind);
    final filtered = records.where((record) {
      if (from != null && record.measuredOn.isBefore(from)) return false;
      if (through != null && record.measuredOn.isAfter(through)) return false;
      if (beforeDate != null && !record.measuredOn.isBefore(beforeDate)) {
        return false;
      }
      return true;
    }).toList()..sort((a, b) => b.measuredOn.compareTo(a.measuredOn));
    return WeightSuccess(filtered.take(limit).toList());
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

WeightRepositories _weightRepos(
  _FakeWeightRecords records, {
  String? Function()? currentUserId,
}) => WeightRepositories(
  records: records,
  goals: _FakeWeightGoals(),
  authenticatedUserId: currentUserId,
);

Finder _progressScrollable() => find
    .descendant(
      of: find.byKey(const Key('progress_analytics_list')),
      matching: find.byType(Scrollable),
    )
    .first;

Future<void> _pumpProgress(
  WidgetTester tester, {
  required FakeDailyStepsRepository stepsRepo,
  FakeProfileRepositories? profileRepos,
  WeightRepositories? weightRepos,
  AuthRepository? authRepo,
  AuthSessionController? sessionController,
  int refreshVersion = 0,
  double textScale = 1.0,
}) async {
  Widget page = ProgressPage(
    stepsRepository: stepsRepo,
    weightRepositories: weightRepos,
    refreshVersion: refreshVersion,
    clock: () => _fixedNow,
  );
  page = ProfileRepositoryScope(
    repositories: profileRepos?.bundle,
    child: page,
  );
  if (weightRepos != null) {
    page = WeightRepositoryScope(repositories: weightRepos, child: page);
  }
  if (sessionController != null) {
    page = AuthRepositoryScope(
      repository: authRepo,
      sessionController: sessionController,
      child: page,
    );
  }
  await tester.pumpWidget(
    FitTrackMotionScope(
      config: const FitTrackMotionConfig(reducedMotion: true),
      child: MaterialApp(
        theme: AppTheme.dark,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(body: page),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _scrollToStepsSection(WidgetTester tester) async {
  await tester.scrollUntilVisible(
    find.byKey(const Key('progress_daily_steps_section')),
    300,
    scrollable: _progressScrollable(),
  );
  await tester.pumpAndSettle();
}

Future<void> _selectRange(WidgetTester tester, String keySuffix) async {
  final chip = find.byKey(Key('analytics_range_$keySuffix'));
  await Scrollable.ensureVisible(tester.element(chip), alignment: 0.5);
  await tester.pumpAndSettle();
  await tester.tap(chip);
  await tester.pumpAndSettle();
}

String _textOf(WidgetTester tester, String keyName) =>
    tester.widget<Text>(find.byKey(Key(keyName))).data!;

void main() {
  testWidgets(
    'shows total distance, active calories, and transparency note using latest weight priority',
    (tester) async {
      final authRepo = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
        initialUserId: _ownerA,
      );
      final session = AuthSessionController(authRepo);
      await session.start();
      try {
        final stepsRepo = FakeDailyStepsRepository()
          ..goal = _goal(8000)
          ..records[formatStepsDate(_fixedToday)] = _record(0, 6000, 1)
          ..records[formatStepsDate(
            _fixedToday.subtract(const Duration(days: 1)),
          )] = _record(1, 4000, 2);
        final profileRepos = FakeProfileRepositories(
          existingProfile: _personalProfile(heightCm: 170),
          existingFitnessProfile: _fitnessProfile(currentWeightKg: 70),
        );
        final weightRecords = _FakeWeightRecords(
          records: [_weightRecord(80)],
        );
        final weightRepos = _weightRepos(
          weightRecords,
          currentUserId: () => authRepo.currentUserId,
        );

        await _pumpProgress(
          tester,
          stepsRepo: stepsRepo,
          profileRepos: profileRepos,
          weightRepos: weightRepos,
          authRepo: authRepo,
          sessionController: session,
        );
        await _scrollToStepsSection(tester);

        // 10,000 * (170 * 0.00414) = 7,038 m -> 7.04 km.
        // Latest WeightRecord (80 kg) overrides FitnessProfile (70 kg):
        // 80 * 7.038 * 0.50 = 281.52 -> 282 kcal.
        expect(_textOf(tester, 'progress_steps_estimated_distance'), '7.04 km');
        expect(
          _textOf(tester, 'progress_steps_estimated_calories'),
          '282 kcal',
        );
        expect(find.byKey(const Key('progress_steps_stride_note')), findsNothing);
        expect(
          _textOf(tester, 'progress_steps_estimate_note'),
          'Estimates use your current profile measurements.',
        );
        expect(
          find.bySemanticsLabel(
            'Estimated total walking distance: 7.04 km',
          ),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel(
            'Estimated total active walking calories: 282 kcal',
          ),
          findsOneWidget,
        );
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        session.dispose();
        await authRepo.changes.close();
      }
    },
  );

  testWidgets(
    'uses average-stride fallback and FitnessProfile weight when height and WeightRecord are missing',
    (tester) async {
      final stepsRepo = FakeDailyStepsRepository()
        ..records[formatStepsDate(_fixedToday)] = _record(0, 5000, 1);
      final profileRepos = FakeProfileRepositories(
        existingProfile: _personalProfile(heightCm: null),
        existingFitnessProfile: _fitnessProfile(currentWeightKg: 70),
      );
      final weightRepos = _weightRepos(
        _FakeWeightRecords(),
        currentUserId: () => _ownerA,
      );

      await _pumpProgress(
        tester,
        stepsRepo: stepsRepo,
        profileRepos: profileRepos,
        weightRepos: weightRepos,
      );
      await _scrollToStepsSection(tester);

      // 5,000 * 0.72 = 3.60 km; 70 * 3.60 * 0.50 = 126 kcal.
      expect(_textOf(tester, 'progress_steps_estimated_distance'), '3.60 km');
      expect(_textOf(tester, 'progress_steps_estimated_calories'), '126 kcal');
      expect(
        _textOf(tester, 'progress_steps_stride_note'),
        'Est. · average stride',
      );
      expect(
        _textOf(tester, 'progress_steps_estimate_note'),
        'Estimates use your current profile measurements.',
      );
    },
  );

  testWidgets(
    'shows Add weight to estimate when both WeightRecord and FitnessProfile weight are missing',
    (tester) async {
      final stepsRepo = FakeDailyStepsRepository()
        ..records[formatStepsDate(_fixedToday)] = _record(0, 5000, 1);
      final profileRepos = FakeProfileRepositories(
        existingProfile: _personalProfile(heightCm: 170),
        existingFitnessProfile: _fitnessProfile(currentWeightKg: null),
      );
      final weightRepos = _weightRepos(
        _FakeWeightRecords(),
        currentUserId: () => _ownerA,
      );

      await _pumpProgress(
        tester,
        stepsRepo: stepsRepo,
        profileRepos: profileRepos,
        weightRepos: weightRepos,
      );
      await _scrollToStepsSection(tester);

      expect(_textOf(tester, 'progress_steps_estimated_distance'), '3.52 km');
      expect(
        _textOf(tester, 'progress_steps_estimated_calories'),
        'Add weight to estimate',
      );
      expect(
        find.bySemanticsLabel(
          'Estimated total active walking calories unavailable. Add weight to estimate.',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('converts distance to miles for imperial preference', (
    tester,
  ) async {
    final stepsRepo = FakeDailyStepsRepository()
      ..records[formatStepsDate(_fixedToday)] = _record(0, 10000, 1);
    final profileRepos = FakeProfileRepositories(
      existingProfile: _personalProfile(
        heightCm: 170,
        unit: MeasurementSystem.imperial,
      ),
      existingFitnessProfile: _fitnessProfile(currentWeightKg: 80),
    );
    final weightRepos = _weightRepos(
      _FakeWeightRecords(),
      currentUserId: () => _ownerA,
    );

    await _pumpProgress(
      tester,
      stepsRepo: stepsRepo,
      profileRepos: profileRepos,
      weightRepos: weightRepos,
    );
    await _scrollToStepsSection(tester);

    // 7.038 km / 1.609344 = 4.373... -> 4.37 mi; 80 * 7.038 * 0.50 = 282 kcal.
    expect(_textOf(tester, 'progress_steps_estimated_distance'), '4.37 mi');
    expect(_textOf(tester, 'progress_steps_estimated_calories'), '282 kcal');
  });

  testWidgets(
    'shows 0 km and 0 kcal for legitimate recorded zero-step range even without weight',
    (tester) async {
      final stepsRepo = FakeDailyStepsRepository()
        ..records[formatStepsDate(_fixedToday)] = _record(0, 0, 1);
      final profileRepos = FakeProfileRepositories(
        existingProfile: _personalProfile(heightCm: 170),
        existingFitnessProfile: _fitnessProfile(currentWeightKg: null),
      );
      final weightRepos = _weightRepos(
        _FakeWeightRecords(),
        currentUserId: () => _ownerA,
      );

      await _pumpProgress(
        tester,
        stepsRepo: stepsRepo,
        profileRepos: profileRepos,
        weightRepos: weightRepos,
      );
      await _scrollToStepsSection(tester);

      expect(_textOf(tester, 'progress_steps_estimated_distance'), '0 km');
      expect(_textOf(tester, 'progress_steps_estimated_calories'), '0 kcal');
      expect(
        _textOf(tester, 'progress_steps_estimate_note'),
        'Estimates use your current profile measurements.',
      );
    },
  );

  testWidgets(
    'omits estimates for empty unrecorded range and unavailable step summary',
    (tester) async {
      final emptyRepo = FakeDailyStepsRepository();
      final profileRepos = FakeProfileRepositories(
        existingProfile: _personalProfile(heightCm: 170),
        existingFitnessProfile: _fitnessProfile(currentWeightKg: 80),
      );

      await _pumpProgress(
        tester,
        stepsRepo: emptyRepo,
        profileRepos: profileRepos,
      );
      await _scrollToStepsSection(tester);

      expect(find.byKey(const Key('progress_steps_empty')), findsOneWidget);
      expect(find.byKey(const Key('progress_steps_estimates')), findsNothing);

      final failingRepo = FakeDailyStepsRepository()
        ..listFailure = DailyStepsFailureKind.unavailable;
      await _pumpProgress(
        tester,
        stepsRepo: failingRepo,
        profileRepos: profileRepos,
      );
      await _scrollToStepsSection(tester);

      expect(find.byKey(const Key('progress_steps_error')), findsOneWidget);
      expect(find.byKey(const Key('progress_steps_estimates')), findsNothing);
    },
  );

  testWidgets(
    'recalculates totals when date range changes without reloading profile',
    (tester) async {
      final stepsRepo = FakeDailyStepsRepository()
        ..records[formatStepsDate(_fixedToday)] = _record(0, 10000, 1)
        ..records[formatStepsDate(
          _fixedToday.subtract(const Duration(days: 10)),
        )] = _record(10, 10000, 2);
      final profileRepos = FakeProfileRepositories(
        existingProfile: _personalProfile(heightCm: 170),
        existingFitnessProfile: _fitnessProfile(currentWeightKg: 80),
      );
      final weightRepos = _weightRepos(
        _FakeWeightRecords(records: [_weightRecord(80)]),
        currentUserId: () => _ownerA,
      );

      await _pumpProgress(
        tester,
        stepsRepo: stepsRepo,
        profileRepos: profileRepos,
        weightRepos: weightRepos,
      );
      final initialProfileLoads = profileRepos.profile.loadCalls;

      await _selectRange(tester, 'sevenDays');
      await _scrollToStepsSection(tester);
      expect(_textOf(tester, 'progress_steps_estimated_distance'), '7.04 km');
      expect(_textOf(tester, 'progress_steps_estimated_calories'), '282 kcal');

      await _selectRange(tester, 'thirtyDays');
      await _scrollToStepsSection(tester);
      // 20,000 * 0.7038 = 14.076 km -> 14.1 km; 80 * 14.076 * 0.50 = 563 kcal.
      expect(_textOf(tester, 'progress_steps_estimated_distance'), '14.1 km');
      expect(_textOf(tester, 'progress_steps_estimated_calories'), '563 kcal');
      expect(profileRepos.profile.loadCalls, initialProfileLoads);
    },
  );

  testWidgets(
    'recalculates estimates when profile measurements change on refresh',
    (tester) async {
      final stepsRepo = FakeDailyStepsRepository()
        ..records[formatStepsDate(_fixedToday)] = _record(0, 10000, 1);
      final profileRepos = FakeProfileRepositories(
        existingProfile: _personalProfile(
          heightCm: 170,
          unit: MeasurementSystem.metric,
        ),
        existingFitnessProfile: _fitnessProfile(currentWeightKg: 70),
      );
      final weightRepos = _weightRepos(
        _FakeWeightRecords(),
        currentUserId: () => _ownerA,
      );

      await _pumpProgress(
        tester,
        stepsRepo: stepsRepo,
        profileRepos: profileRepos,
        weightRepos: weightRepos,
      );
      await _scrollToStepsSection(tester);
      expect(_textOf(tester, 'progress_steps_estimated_distance'), '7.04 km');
      expect(_textOf(tester, 'progress_steps_estimated_calories'), '246 kcal');

      profileRepos.profile.existingProfile = _personalProfile(
        heightCm: 180,
        unit: MeasurementSystem.imperial,
      );
      profileRepos.fitness.existingProfile = _fitnessProfile(
        currentWeightKg: 90,
      );
      await _pumpProgress(
        tester,
        stepsRepo: stepsRepo,
        profileRepos: profileRepos,
        weightRepos: weightRepos,
        refreshVersion: 1,
      );
      await _scrollToStepsSection(tester);

      // 10,000 * (180 * 0.00414) = 7.452 km -> 4.63 mi; 90 * 7.452 * 0.50 = 335 kcal.
      expect(_textOf(tester, 'progress_steps_estimated_distance'), '4.63 mi');
      expect(_textOf(tester, 'progress_steps_estimated_calories'), '335 kcal');
    },
  );

  testWidgets(
    'blocks FitnessProfile weight fallback when weight read fails with ownershipMismatch',
    (tester) async {
      final stepsRepo = FakeDailyStepsRepository()
        ..records[formatStepsDate(_fixedToday)] = _record(0, 5000, 1);
      final profileRepos = FakeProfileRepositories(
        existingProfile: _personalProfile(heightCm: 170),
        existingFitnessProfile: _fitnessProfile(currentWeightKg: 70),
      );
      final weightRecords = _FakeWeightRecords()
        ..historyFailure = WeightFailureKind.ownershipMismatch
        ..latestFailure = WeightFailureKind.ownershipMismatch;
      final weightRepos = _weightRepos(
        weightRecords,
        currentUserId: () => _ownerA,
      );

      await _pumpProgress(
        tester,
        stepsRepo: stepsRepo,
        profileRepos: profileRepos,
        weightRepos: weightRepos,
      );
      await _scrollToStepsSection(tester);

      expect(_textOf(tester, 'progress_steps_estimated_distance'), '3.52 km');
      expect(
        _textOf(tester, 'progress_steps_estimated_calories'),
        'Add weight to estimate',
      );
    },
  );

  testWidgets(
    'clears stale estimates on account switch and sign-out',
    (tester) async {
      final authRepo = FakeAuthRepository(
        initialStatus: AuthSessionStatus.authenticated,
        initialUserId: _ownerA,
      );
      final session = AuthSessionController(authRepo);
      await session.start();
      try {
        final stepsRepo = FakeDailyStepsRepository()
          ..records[formatStepsDate(_fixedToday)] = _record(
            0,
            10000,
            1,
            owner: _ownerA,
          );
        final profileRepos = FakeProfileRepositories(
          existingProfile: _personalProfile(owner: _ownerA, heightCm: 170),
          existingFitnessProfile: _fitnessProfile(
            owner: _ownerA,
            currentWeightKg: 80,
          ),
        );
        final weightRecords = _FakeWeightRecords(
          records: [_weightRecord(80, owner: _ownerA)],
        );
        final weightRepos = _weightRepos(
          weightRecords,
          currentUserId: () => authRepo.currentUserId,
        );

        await _pumpProgress(
          tester,
          stepsRepo: stepsRepo,
          profileRepos: profileRepos,
          weightRepos: weightRepos,
          authRepo: authRepo,
          sessionController: session,
        );
        await _scrollToStepsSection(tester);
        expect(_textOf(tester, 'progress_steps_estimated_distance'), '7.04 km');
        expect(
          _textOf(tester, 'progress_steps_estimated_calories'),
          '282 kcal',
        );

        // Switch to owner B with completely different steps, height, weight, and unit.
        stepsRepo.records
          ..clear()
          ..[formatStepsDate(_fixedToday)] = _record(
            0,
            5000,
            2,
            owner: _ownerB,
          );
        profileRepos.profile
          ..ownerUserId = _ownerB
          ..existingProfile = _personalProfile(
            owner: _ownerB,
            heightCm: 180,
            unit: MeasurementSystem.imperial,
          );
        profileRepos.fitness
          ..ownerUserId = _ownerB
          ..existingProfile = _fitnessProfile(
            owner: _ownerB,
            currentWeightKg: 65,
          );
        weightRecords.records = [_weightRecord(65, owner: _ownerB)];
        authRepo.emitSession(AuthSessionStatus.authenticated, userId: _ownerB);
        await tester.pumpAndSettle();
        await _scrollToStepsSection(tester);

        // 5,000 * 0.7452 = 3.726 km -> 2.32 mi; 65 * 3.726 * 0.50 = 121 kcal.
        expect(_textOf(tester, 'progress_steps_estimated_distance'), '2.32 mi');
        expect(
          _textOf(tester, 'progress_steps_estimated_calories'),
          '121 kcal',
        );
        expect(find.text('7.04 km'), findsNothing);
        expect(find.text('282 kcal'), findsNothing);

        // Sign out clears estimates completely.
        authRepo.emitSession(AuthSessionStatus.unauthenticated, userId: null);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('progress_steps_estimates')), findsNothing);
        expect(find.text('2.32 mi'), findsNothing);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        session.dispose();
        await authRepo.changes.close();
      }
    },
  );

  testWidgets(
    'stacks cleanly on narrow 320px viewport at 2.0x text scale without overflow',
    (tester) async {
      tester.view.physicalSize = const Size(320, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final semantics = tester.ensureSemantics();
      try {
        final stepsRepo = FakeDailyStepsRepository()
          ..goal = _goal(8000)
          ..records[formatStepsDate(_fixedToday)] = _record(0, 6000, 1);
        final profileRepos = FakeProfileRepositories(
          existingProfile: _personalProfile(heightCm: 170),
          existingFitnessProfile: _fitnessProfile(currentWeightKg: 80),
        );
        await _pumpProgress(
          tester,
          stepsRepo: stepsRepo,
          profileRepos: profileRepos,
          textScale: 2.0,
        );
        await _scrollToStepsSection(tester);

        expect(
          find.byKey(const Key('progress_steps_estimates')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('progress_steps_history_chart')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('progress_long_term_range_selector')),
          findsOneWidget,
        );
        expect(_textOf(tester, 'progress_steps_estimated_distance'), '4.22 km');
        expect(
          _textOf(tester, 'progress_steps_estimated_calories'),
          '169 kcal',
        );
        expect(tester.takeException(), isNull);
      } finally {
        semantics.dispose();
      }
    },
  );
}
