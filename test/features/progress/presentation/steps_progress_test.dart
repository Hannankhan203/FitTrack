import 'dart:async';

import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/auth/domain/auth_repository.dart';
import 'package:fittrack/features/auth/domain/auth_session.dart';
import 'package:fittrack/features/auth/domain/auth_session_controller.dart';
import 'package:fittrack/features/auth/domain/registration.dart';
import 'package:fittrack/features/auth/presentation/auth_repository_scope.dart';
import 'package:fittrack/features/progress/domain/goal_completion_analytics.dart';
import 'package:fittrack/features/progress/presentation/progress_page.dart';
import 'package:fittrack/features/progress/presentation/progress_timeline_chart.dart';
import 'package:fittrack/features/steps/domain/daily_step_record.dart';
import 'package:fittrack/features/steps/domain/daily_steps_values.dart';
import 'package:fittrack/features/steps/domain/daily_steps_repository.dart';
import 'package:fittrack/features/steps/domain/step_goal.dart';
import 'package:fittrack/features/steps/presentation/daily_steps_history_page.dart';
import 'package:fittrack/shared/widgets/app_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../steps/support/fake_daily_steps_repository.dart';

DateTime _today() {
  final now = DateTime.now();
  return DateTime.utc(now.year, now.month, now.day);
}

DailyStepRecord _record(DateTime date, int count, int id) => DailyStepRecord(
  id: '123e4567-e89b-42d3-a456-426614174${id.toString().padLeft(3, '0')}',
  ownerUserId: fakeStepsOwner,
  calendarDate: date,
  stepCount: count,
  source: StepRecordingSource.manual,
  createdAt: DateTime.utc(2026, 1, 1),
  updatedAt: DateTime.utc(2026, 1, 1),
);

StepGoal _goal(int steps) => StepGoal(
  userId: fakeStepsOwner,
  dailyTarget: steps,
  createdAt: DateTime.utc(2026, 1, 1),
  updatedAt: DateTime.utc(2026, 1, 1),
);

Future<void> _pumpProgress(
  WidgetTester tester,
  FakeDailyStepsRepository repository, {
  int refreshVersion = 0,
  AuthRepository? authRepository,
  AuthSessionController? sessionController,
}) async {
  Widget page = ProgressPage(
    stepsRepository: repository,
    refreshVersion: refreshVersion,
  );
  if (sessionController != null) {
    page = AuthRepositoryScope(
      repository: authRepository,
      sessionController: sessionController,
      child: page,
    );
  }
  await tester.pumpWidget(
    _reducedMotionApp(MaterialApp(home: Scaffold(body: page))),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('step activity date opens history focused to that date', (
    tester,
  ) async {
    final repository = FakeDailyStepsRepository();
    final selected = _today().subtract(const Duration(days: 42));
    await tester.pumpWidget(
      _reducedMotionApp(
        MaterialApp(
          home: DailyStepsHistoryPage(
            repository: repository,
            initialDate: selected,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(repository.requestedRanges.last.$1, selected);
    expect(repository.requestedRanges.last.$2, selected);
    expect(find.textContaining('–'), findsOneWidget);
  });

  testWidgets('Progress reactivation reloads step analytics', (tester) async {
    final repository = FakeDailyStepsRepository();
    await _pumpProgress(tester, repository);
    expect(repository.listCalls, 1);

    await _pumpProgress(tester, repository, refreshVersion: 1);
    expect(repository.listCalls, 2);
  });

  testWidgets('shows historical totals, average, highest day, and goal days', (
    tester,
  ) async {
    final events = StreamController<AuthSession>.broadcast();
    final authRepository = _StepsAuthRepository(
      events.stream,
      initialUserId: fakeStepsOwner,
    );
    final sessionController = AuthSessionController(authRepository);
    await sessionController.start();
    try {
      final todayRecord = _record(_today(), 1000, 0);
      final repository = FakeDailyStepsRepository()
        ..goal = _goal(900)
        ..records[formatStepsDate(_today())] = todayRecord
        ..records[formatStepsDate(_today().subtract(const Duration(days: 1)))] =
            _record(_today().subtract(const Duration(days: 1)), 0, 1)
        ..records[formatStepsDate(_today().subtract(const Duration(days: 8)))] =
            _record(_today().subtract(const Duration(days: 8)), 8000, 2);
      await _pumpProgress(
        tester,
        repository,
        authRepository: authRepository,
        sessionController: sessionController,
      );

      final sevenDaysChip = find.byKey(const Key('analytics_range_sevenDays'));
      await Scrollable.ensureVisible(
        tester.element(sevenDaysChip),
        alignment: 0.5,
      );
      await tester.pumpAndSettle();
      await tester.tap(sevenDaysChip);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('progress_daily_steps_section')),
        300,
        scrollable: _progressScrollable(),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('progress_daily_steps_section')),
        findsOneWidget,
      );
      expect(find.text('1,000'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      expect(find.text('500'), findsOneWidget);
      expect(find.textContaining('1,000 ·'), findsOneWidget);
      expect(
        find.text('Met current goal on 1 of 2 recorded days.'),
        findsOneWidget,
      );
      expect(find.text('Current daily goal: 900 steps.'), findsOneWidget);
      expect(find.byKey(const Key('progress_open_step_history')), findsNothing);
      expect(find.text('View step history'), findsNothing);
      expect(
        repository.requestedRanges.last.$1,
        _today().subtract(const Duration(days: 6)),
      );
      expect(repository.requestedRanges.last.$2, _today());

      // Individual Steps rows in Activity History still open DailyStepsHistoryPage.
      final activityStepRow = find.byKey(
        Key('progress_activity_steps:${todayRecord.id}'),
      );
      await tester.scrollUntilVisible(
        activityStepRow,
        400,
        scrollable: _progressScrollable(),
      );
      await tester.pumpAndSettle();
      await tester.tap(activityStepRow);
      await tester.pumpAndSettle();
      expect(find.byType(DailyStepsHistoryPage), findsOneWidget);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      sessionController.dispose();
      await events.close();
    }
  });

  testWidgets(
    'step chart plots saved dates, including zero, with current goal',
    (tester) async {
      tester.view.physicalSize = const Size(320, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final semantics = tester.ensureSemantics();
      try {
        final missingDate = _today().subtract(const Duration(days: 1));
        final olderDate = _today().subtract(const Duration(days: 2));
        final repository = FakeDailyStepsRepository()
          ..goal = _goal(900)
          ..records[formatStepsDate(_today())] = _record(_today(), 0, 0)
          ..records[formatStepsDate(olderDate)] = _record(olderDate, 1200, 1);
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: ThemeData(
                colorSchemeSeed: Colors.blue,
                brightness: Brightness.dark,
                useMaterial3: true,
              ),
              home: Scaffold(body: ProgressPage(stepsRepository: repository)),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(1.5)),
                child: child!,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final sevenDaysChip = find.byKey(
          const Key('analytics_range_sevenDays'),
        );
        await Scrollable.ensureVisible(
          tester.element(sevenDaysChip),
          alignment: 0.5,
        );
        await tester.pumpAndSettle();
        final chipRect = tester.getRect(sevenDaysChip);
        expect(chipRect.top, greaterThanOrEqualTo(0));
        expect(chipRect.bottom, lessThanOrEqualTo(760));
        await tester.tap(sevenDaysChip);
        await tester.pumpAndSettle();
        expect(tester.widget<ChoiceChip>(sevenDaysChip).selected, isTrue);
        expect(
          repository.requestedRanges.last.$1,
          _today().subtract(const Duration(days: 6)),
        );
        expect(repository.requestedRanges.last.$2, _today());
        await tester.scrollUntilVisible(
          find.byKey(const Key('progress_steps_history_chart')),
          300,
          scrollable: _progressScrollable(),
        );
        await tester.pumpAndSettle();

        expect(
          find.descendant(
            of: find.byKey(const Key('progress_long_term_range_selector')),
            matching: find.text('7 days'),
          ),
          findsOneWidget,
        );
        expect(find.text('7 days · recorded entries'), findsOneWidget);
        expect(find.text('Recorded steps · steps'), findsOneWidget);
        expect(find.text('Current goal · 900 steps'), findsOneWidget);
        expect(find.text('No recorded data'), findsOneWidget);
        expect(find.textContaining('not stored'), findsNothing);
        final label = tester
            .getSemantics(find.byKey(const Key('progress_steps_history_chart')))
            .label;
        expect(label, contains('0 steps'));
        expect(label, contains('1200 steps'));
        final chartContext = tester.element(
          find.byKey(const Key('progress_steps_history_chart')),
        );
        final missingDateLabel = MaterialLocalizations.of(chartContext)
            .formatFullDate(missingDate);
        expect(label, isNot(contains(missingDateLabel)));
        expect(label, contains('5 unrecorded dates preserved as gaps'));
        expect(label, contains('not counted as zero'));
        expect(label, contains('Current daily goal: 900 steps.'));
        expect(label, isNot(contains('not stored')));
        expect(label, isNot(contains('historical target')));

        final chartWidget = tester.widget<ProgressTimelineChart>(
          find.descendant(
            of: find.byKey(const Key('progress_daily_steps_section')),
            matching: find.byType(ProgressTimelineChart),
          ),
        );
        expect(chartWidget.goalMetric, DailyProgressGoalMetric.steps);
        final todayBucket = chartWidget.series.buckets.last;
        chartWidget.onBucketSelected!(todayBucket);
        await tester.pumpAndSettle();
        final zeroReadout = tester.widget<Text>(
          find.byKey(const Key('progress_steps_selected_readout')),
        );
        expect(zeroReadout.data, contains('0 steps'));
        expect(zeroReadout.data, contains('not met · 900 steps remaining'));

        final recordedBucket = chartWidget.series.buckets.firstWhere(
          (bucket) =>
              bucket.start.year == olderDate.year &&
              bucket.start.month == olderDate.month &&
              bucket.start.day == olderDate.day,
        );
        chartWidget.onBucketSelected!(recordedBucket);
        await tester.pumpAndSettle();
        final recordedReadout = tester.widget<Text>(
          find.byKey(const Key('progress_steps_selected_readout')),
        );
        expect(recordedReadout.data, contains('1,200 steps'));
        expect(recordedReadout.data, contains('met · 300 steps over goal'));

        final missingBucket = chartWidget.series.buckets.firstWhere(
          (bucket) =>
              bucket.start.year == missingDate.year &&
              bucket.start.month == missingDate.month &&
              bucket.start.day == missingDate.day,
        );
        chartWidget.onBucketSelected!(missingBucket);
        await tester.pumpAndSettle();
        final missingReadout = tester.widget<Text>(
          find.byKey(const Key('progress_steps_selected_readout')),
        );
        expect(missingReadout.data, contains('not recorded'));
        expect(tester.takeException(), isNull);
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets('step progress uses bounded pages and exclusive cursors', (
    tester,
  ) async {
    final repository = FakeDailyStepsRepository()..goal = _goal(5000);
    final page1 = List.generate(100, (offset) {
      final date = _today().subtract(Duration(days: offset));
      return _record(date, offset == 29 ? 0 : 100, offset);
    });
    final page2 = List.generate(5, (index) {
      final offset = 100 + index;
      final date = _today().subtract(Duration(days: offset));
      return _record(date, 100, offset);
    });
    repository.listPageOverride = (call, _) => switch (call) {
      1 => page1,
      2 => page2,
      _ => const <DailyStepRecord>[],
    };
    await _pumpProgress(tester, repository);

    expect(find.byKey(const Key('analytics_range_ninetyDays')), findsNothing);
    expect(find.byKey(const Key('analytics_range_allHistory')), findsNothing);
    expect(
      repository.requestedRanges.last.$1,
      _today().subtract(const Duration(days: 29)),
    );
    expect(repository.requestedRanges.last.$2, _today());
    expect(repository.requestedLimits.every((limit) => limit == 100), isTrue);
    expect(repository.listCalls, 2);
    expect(repository.requestedCursors.first, isNull);
    expect(repository.requestedCursors[1], page1.last.calendarDate);
    expect(repository.requestedCursors, hasLength(2));
    await tester.scrollUntilVisible(
      find.byKey(const Key('progress_daily_steps_section')),
      300,
      scrollable: _progressScrollable(),
    );
    await tester.pumpAndSettle();
    expect(find.text('2,900'), findsOneWidget);
    expect(find.text('30'), findsOneWidget);
    expect(find.text('96.7'), findsOneWidget);
    expect(find.text('Current goal · 5,000 steps'), findsOneWidget);
    expect(find.text('Current daily goal: 5,000 steps.'), findsOneWidget);
  });

  testWidgets('repeated step page stops and marks known totals partial', (
    tester,
  ) async {
    final repository = FakeDailyStepsRepository();
    final page = List.generate(100, (offset) {
      final date = _today().subtract(Duration(days: offset));
      return _record(date, 1, offset);
    });
    repository.listPageOverride = (_, _) => page;
    await _pumpProgress(tester, repository);
    final sevenDaysChip = find.byKey(const Key('analytics_range_sevenDays'));
    await Scrollable.ensureVisible(
      tester.element(sevenDaysChip),
      alignment: 0.5,
    );
    await tester.pumpAndSettle();
    await tester.tap(sevenDaysChip);
    await tester.pumpAndSettle();

    expect(repository.listCalls, 4);
    await tester.scrollUntilVisible(
      find.byKey(const Key('progress_daily_steps_section')),
      300,
      scrollable: _progressScrollable(),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('progress_steps_partial')), findsOneWidget);
    final totalItem = find.byKey(const Key('steps_summary_total'));
    expect(
      find.descendant(of: totalItem, matching: find.text('7')),
      findsOneWidget,
    );
  });

  testWidgets('empty history and missing or unavailable goals are explicit', (
    tester,
  ) async {
    final repository = FakeDailyStepsRepository();
    await _pumpProgress(tester, repository);
    await tester.scrollUntilVisible(
      find.byKey(const Key('progress_daily_steps_section')),
      300,
      scrollable: _progressScrollable(),
    );
    await tester.pumpAndSettle();
    expect(find.text('No recorded step days in this range.'), findsOneWidget);
    expect(find.text('No daily step goal is set.'), findsOneWidget);
    expect(find.text('Not recorded'), findsNWidgets(3));
    expect(find.text('Not set'), findsNothing);

    repository.goalReadFailure = DailyStepsFailureKind.unavailable;
    final scrollable = _progressScrollable();
    final position = tester.state<ScrollableState>(scrollable).position;
    position.jumpTo(position.minScrollExtent);
    await tester.pumpAndSettle();
    await tester.drag(_progressScrollable(), const Offset(0, 400));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Daily goal data is unavailable.'),
      300,
      scrollable: scrollable,
    );
    expect(find.text('Daily goal data is unavailable.'), findsOneWidget);
  });

  testWidgets(
    'Daily activity heading aligns icon well and steps card stacks at 320 px with enlarged text',
    (tester) async {
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repository = FakeDailyStepsRepository()
        ..goal = _goal(8000)
        ..records[formatStepsDate(_today())] = _record(_today(), 9500, 0)
        ..records[formatStepsDate(_today().subtract(const Duration(days: 1)))] =
            _record(_today().subtract(const Duration(days: 1)), 4200, 1);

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
                    body: ProgressPage(
                      key: ValueKey((theme.brightness, scale)),
                      stepsRepository: repository,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final headingFinder = find.byKey(const Key('daily_activity_heading'));
        await tester.scrollUntilVisible(
          headingFinder,
          250,
          scrollable: _progressScrollable(),
        );
        await tester.pumpAndSettle();

        final headingIcon = find.descendant(
          of: headingFinder,
          matching: find.byIcon(Icons.directions_walk_outlined),
        );
        final headingText = find.descendant(
          of: headingFinder,
          matching: find.text('Daily activity'),
        );
        expect(
          (tester.getCenter(headingIcon).dy - tester.getCenter(headingText).dy)
              .abs(),
          lessThanOrEqualTo(1.0),
        );

        await tester.scrollUntilVisible(
          find.text('Average per recorded day'),
          250,
          scrollable: _progressScrollable(),
        );
        await tester.pumpAndSettle();

        final summaryStrip = find.byKey(const Key('steps_summary_strip'));
        expect(
          find.descendant(of: summaryStrip, matching: find.byType(AppCard)),
          findsNothing,
        );
        expect(
          find.descendant(
            of: summaryStrip,
            matching: find.byType(DecoratedBox),
          ),
          findsNothing,
        );
        final totalRect = tester.getRect(
          find.byKey(const Key('steps_summary_total')),
        );
        final averageRect = tester.getRect(
          find.byKey(const Key('steps_summary_average')),
        );
        expect(totalRect.width, closeTo(averageRect.width, 1.0));
        expect(averageRect.top, greaterThan(totalRect.bottom - 1.0));
        expect(find.text('Current goal · 8,000 steps'), findsOneWidget);
        expect(find.text('Current daily goal: 8,000 steps.'), findsOneWidget);
        expect(
          find.byKey(const Key('progress_open_step_history')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'Daily step progress loading semantics and error retry preserve 48px target',
    (tester) async {
      final semanticsHandle = tester.ensureSemantics();
      try {
        final gate = Completer<void>();
        final repository = FakeDailyStepsRepository()
          ..listGate = gate
          ..listFailure = DailyStepsFailureKind.unavailable;

        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              theme: AppTheme.light,
              home: Scaffold(body: ProgressPage(stepsRepository: repository)),
            ),
          ),
        );
        await tester.pump();

        expect(find.byKey(const Key('progress_steps_loading')), findsOneWidget);
        expect(
          find.bySemanticsLabel('Loading daily step progress'),
          findsOneWidget,
        );

        gate.complete();
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('progress_steps_error')), findsOneWidget);
        final retryButton = find.byKey(const Key('retry_progress_steps'));
        expect(tester.getSize(retryButton).height, greaterThanOrEqualTo(48));

        repository
          ..listGate = null
          ..listFailure = null;
        await tester.ensureVisible(retryButton);
        await tester.pumpAndSettle();
        await tester.tap(retryButton);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('progress_steps_error')), findsNothing);
        expect(find.byKey(const Key('progress_steps_empty')), findsOneWidget);
        expect(tester.takeException(), isNull);
      } finally {
        semanticsHandle.dispose();
      }
    },
  );
}

Finder _progressScrollable() => find
    .descendant(
      of: find.byKey(const Key('progress_analytics_list')),
      matching: find.byType(Scrollable),
    )
    .first;

Widget _reducedMotionApp(Widget app) => FitTrackMotionScope(
  config: const FitTrackMotionConfig(reducedMotion: true),
  child: app,
);

class _StepsAuthRepository implements AuthRepository {
  _StepsAuthRepository(this.events, {required this.initialUserId});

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
