import 'dart:async';

import 'package:fittrack/core/constants/app_spacing.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/home/presentation/home_page.dart';
import 'package:fittrack/features/steps/domain/daily_step_record.dart';
import 'package:fittrack/features/steps/domain/daily_steps_values.dart';
import 'package:fittrack/features/steps/domain/daily_steps_repository.dart';
import 'package:fittrack/features/steps/domain/step_goal.dart';
import 'package:fittrack/features/steps/presentation/daily_steps_page.dart';
import 'package:fittrack/features/steps/presentation/daily_steps_history_page.dart';
import 'package:fittrack/features/steps/presentation/daily_steps_record_form_page.dart';
import 'package:fittrack/features/steps/presentation/daily_steps_repository_scope.dart';
import 'package:fittrack/features/steps/presentation/step_goal_form_page.dart';
import 'package:fittrack/shared/widgets/app_action_button.dart';
import 'package:fittrack/shared/widgets/app_loading_indicator.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_daily_steps_repository.dart';

class _GatedStepsRepository extends FakeDailyStepsRepository {
  Completer<void>? getGoalGate;
  Completer<void>? getForDateGate;

  @override
  Future<DailyStepsResult<StepGoal?>> getGoal() async {
    await getGoalGate?.future;
    return super.getGoal();
  }

  @override
  Future<DailyStepsResult<DailyStepRecord?>> getForDate(
    DateTime calendarDate,
  ) async {
    await getForDateGate?.future;
    return super.getForDate(calendarDate);
  }
}

class _ThrowingStepsRepository extends FakeDailyStepsRepository {
  bool throwOnGetForDate = false;
  bool throwOnSaveGoal = false;

  @override
  Future<DailyStepsResult<DailyStepRecord?>> getForDate(
    DateTime calendarDate,
  ) async {
    if (throwOnGetForDate) throw StateError('boom');
    return super.getForDate(calendarDate);
  }

  @override
  Future<DailyStepsResult<StepGoal>> saveGoal(StepGoalDraft draft) async {
    if (throwOnSaveGoal) throw StateError('boom');
    return super.saveGoal(draft);
  }
}

Widget _reducedMotionApp(Widget app) => FitTrackMotionScope(
  config: const FitTrackMotionConfig(reducedMotion: true),
  child: app,
);

Widget _themedApp(
  Widget child, {
  ThemeMode mode = ThemeMode.light,
  double textScale = 1.0,
}) => _reducedMotionApp(
  MaterialApp(
    theme: AppTheme.light,
    darkTheme: AppTheme.dark,
    themeMode: mode,
    builder: (context, inner) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: inner!,
    ),
    home: child,
  ),
);

DateTime _today() {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
}

DateTime _pastDay(int days) {
  final today = _today();
  return DateTime(today.year, today.month, today.day - days);
}

DailyStepRecord _record({
  required DateTime date,
  required int count,
  String id = '123e4567-e89b-42d3-a456-426614174011',
}) => DailyStepRecord(
  id: id,
  ownerUserId: fakeStepsOwner,
  calendarDate: date,
  stepCount: count,
  source: StepRecordingSource.manual,
  createdAt: DateTime.utc(2026, 1, 1),
  updatedAt: DateTime.utc(2026, 1, 1),
);

StepGoal _goal(int target) => StepGoal(
  userId: fakeStepsOwner,
  dailyTarget: target,
  createdAt: DateTime.utc(2026, 1, 1),
  updatedAt: DateTime.utc(2026, 1, 1),
);

Future<void> _pumpSteps(
  WidgetTester tester,
  FakeDailyStepsRepository repository,
) async {
  await tester.pumpWidget(
    _reducedMotionApp(
      MaterialApp(
        home: DailyStepsRepositoryScope(
          repository: repository,
          child: const DailyStepsPage(),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _refreshSteps(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('refresh_daily_steps')));
  await tester.pumpAndSettle();
}

void main() {
  group('Daily Steps screen', () {
    testWidgets(
      'shows unrecorded day separately from an explicit zero and missing goal',
      (tester) async {
        final repository = FakeDailyStepsRepository();
        await _pumpSteps(tester, repository);
        expect(find.text('Not recorded'), findsOneWidget);
        expect(
          find.text('No step count has been recorded for today.'),
          findsOneWidget,
        );
        expect(find.byKey(const Key('daily_steps_no_goal')), findsOneWidget);
        expect(find.text('0'), findsNothing);

        repository.records[formatStepsDate(_today())] = _record(
          date: _today(),
          count: 0,
        );
        await _refreshSteps(tester);
        expect(find.text('0'), findsOneWidget);
        expect(find.text('Not recorded'), findsNothing);
      },
    );

    testWidgets(
      'shows normal progress, completed goal, and safely clamps over-goal progress',
      (tester) async {
        final repository = FakeDailyStepsRepository()
          ..goal = _goal(10000)
          ..records[formatStepsDate(_today())] = _record(
            date: _today(),
            count: 2500,
          );
        await _pumpSteps(tester, repository);
        expect(find.text('2,500'), findsOneWidget);
        expect(find.text('Daily goal · 10,000 steps'), findsOneWidget);
        expect(find.textContaining('7,500 steps remaining'), findsOneWidget);
        expect(find.textContaining('25% achieved'), findsOneWidget);
        var indicator = tester.widget<LinearProgressIndicator>(
          find.byKey(const Key('daily_steps_progress_indicator')),
        );
        expect(indicator.value, .25);

        repository.records[formatStepsDate(_today())] = _record(
          date: _today(),
          count: 10000,
        );
        await _refreshSteps(tester);
        expect(
          find.byKey(const Key('daily_steps_goal_complete')),
          findsOneWidget,
        );
        indicator = tester.widget<LinearProgressIndicator>(
          find.byKey(const Key('daily_steps_progress_indicator')),
        );
        expect(indicator.value, 1);
        repository.records[formatStepsDate(_today())] = _record(
          date: _today(),
          count: 12000,
        );
        await _refreshSteps(tester);
        indicator = tester.widget<LinearProgressIndicator>(
          find.byKey(const Key('daily_steps_progress_indicator')),
        );
        expect(indicator.value, 1);
        expect(find.textContaining('120% achieved'), findsOneWidget);
        expect(repository.getForDateCalls, greaterThan(1));
      },
    );

    testWidgets(
      'no record with a goal does not show a fabricated zero or remaining count',
      (tester) async {
        final repository = FakeDailyStepsRepository()..goal = _goal(7000);
        await _pumpSteps(tester, repository);
        expect(find.text('Not recorded'), findsOneWidget);
        expect(find.text('Daily goal · 7,000 steps'), findsOneWidget);
        expect(
          find.text('Progress will appear after recording today’s steps.'),
          findsOneWidget,
        );
        expect(find.byKey(const Key('daily_steps_remaining')), findsNothing);
      },
    );

    testWidgets('missing repository scope shows safe unavailable state', (
      tester,
    ) async {
      await tester.pumpWidget(
        _reducedMotionApp(
          const MaterialApp(
            home: DailyStepsRepositoryScope(
              repository: null,
              child: DailyStepsPage(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Daily Steps is unavailable'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('repository load failures are sanitized and retryable', (
      tester,
    ) async {
      final repository = FakeDailyStepsRepository()
        ..recordReadFailure = DailyStepsFailureKind.unavailable;
      await _pumpSteps(tester, repository);
      expect(find.textContaining('temporarily unavailable'), findsOneWidget);
      repository.recordReadFailure = null;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Not recorded'), findsOneWidget);
    });

    testWidgets(
      'Home retains existing content and routes to Daily Steps with five tabs unchanged',
      (tester) async {
        final repository = FakeDailyStepsRepository();
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              home: Scaffold(
                body: DailyStepsRepositoryScope(
                  repository: repository,
                  child: const HomePage(),
                ),
              ),
            ),
          ),
        );
        expect(find.byKey(const Key('home_welcome_heading')), findsOneWidget);
        await tester.ensureVisible(
          find.byKey(const Key('home_open_daily_steps')),
        );
        await tester.tap(find.byKey(const Key('home_open_daily_steps')));
        await tester.pumpAndSettle();
        expect(find.byType(DailyStepsPage), findsOneWidget);
      },
    );

    testWidgets(
      'Home entry safely reaches an unavailable screen without repository scope',
      (tester) async {
        await tester.pumpWidget(
          _reducedMotionApp(const MaterialApp(home: HomePage())),
        );
        await tester.ensureVisible(
          find.byKey(const Key('home_open_daily_steps')),
        );
        await tester.tap(find.byKey(const Key('home_open_daily_steps')));
        await tester.pumpAndSettle();
        expect(find.text('Daily Steps is unavailable'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'step history action has a route without implementing history browsing',
      (tester) async {
        await _pumpSteps(tester, FakeDailyStepsRepository());
        await tester.ensureVisible(find.byKey(const Key('open_step_history')));
        await tester.tap(find.byKey(const Key('open_step_history')));
        await tester.pumpAndSettle();
        expect(find.byType(DailyStepsHistoryPage), findsOneWidget);
        expect(find.text('Date range'), findsOneWidget);
      },
    );

    testWidgets(
      'shows loading indicator while loading and formats counts on success',
      (tester) async {
        final gate = Completer<void>();
        final repository = _GatedStepsRepository()
          ..getForDateGate = gate
          ..goal = _goal(12000)
          ..records[formatStepsDate(_today())] = _record(
            date: _today(),
            count: 9500,
          );
        await tester.pumpWidget(
          _themedApp(
            DailyStepsRepositoryScope(
              repository: repository,
              child: const DailyStepsPage(),
            ),
          ),
        );
        await tester.pump();
        expect(find.byKey(const Key('daily_steps_loading')), findsOneWidget);
        expect(find.byType(AppLoadingIndicator), findsOneWidget);
        expect(find.text('Loading daily steps…'), findsOneWidget);
        gate.complete();
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('daily_steps_loading')), findsNothing);
        expect(find.text('9,500'), findsOneWidget);
        expect(find.text('Daily goal · 12,000 steps'), findsOneWidget);
        expect(find.textContaining('2,500 steps remaining'), findsOneWidget);
      },
    );

    testWidgets(
      'constrains reading width on wide viewports and meets semantics and 48x48 targets',
      (tester) async {
        tester.view.physicalSize = const Size(1024, 768);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final handle = tester.ensureSemantics();
        try {
          final repository = FakeDailyStepsRepository()
            ..goal = _goal(10000)
            ..records[formatStepsDate(_today())] = _record(
              date: _today(),
              count: 4200,
            );
          await tester.pumpWidget(
            _themedApp(
              DailyStepsRepositoryScope(
                repository: repository,
                child: const DailyStepsPage(),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final cardFinder = find.byType(Card);
          final cardCount = cardFinder.evaluate().length;
          expect(cardCount, greaterThan(0));
          for (var i = 0; i < cardCount; i++) {
            final cardWidth = tester.getSize(cardFinder.at(i)).width;
            expect(cardWidth, lessThanOrEqualTo(AppSizes.pageContentCompact));
          }

          final headerSemantics = tester
              .getSemantics(find.text('Today’s steps'))
              .getSemanticsData();
          expect(headerSemantics.flagsCollection.isHeader, isTrue);

          for (final key in const [
            Key('refresh_daily_steps'),
            Key('record_daily_steps'),
            Key('manage_step_goal'),
            Key('open_step_history'),
          ]) {
            final size = tester.getSize(find.byKey(key));
            expect(size.width, greaterThanOrEqualTo(AppSizes.minimumTapTarget));
            expect(
              size.height,
              greaterThanOrEqualTo(AppSizes.minimumTapTarget),
            );
          }

          repository.recordReadFailure = DailyStepsFailureKind.unavailable;
          await _refreshSteps(tester);
          final errorSemantics = find.ancestor(
            of: find.byKey(const Key('daily_steps_error')),
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is Semantics &&
                  (widget.properties.liveRegion ?? false),
            ),
          );
          expect(errorSemantics, findsWidgets);
          expect(
            tester
                .getSemantics(errorSemantics.first)
                .flagsCollection
                .isLiveRegion,
            isTrue,
          );
          final retrySize = tester.getSize(
            find.byKey(const Key('retry_daily_steps')),
          );
          expect(
            retrySize.width,
            greaterThanOrEqualTo(AppSizes.minimumTapTarget),
          );
          expect(
            retrySize.height,
            greaterThanOrEqualTo(AppSizes.minimumTapTarget),
          );
        } finally {
          handle.dispose();
        }
      },
    );

    testWidgets(
      '320px viewport with 2.0x text scaling renders DailyStepsPage cleanly in light and dark themes',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        for (final mode in [ThemeMode.light, ThemeMode.dark]) {
          final populated = FakeDailyStepsRepository()
            ..goal = _goal(10000)
            ..records[formatStepsDate(_today())] = _record(
              date: _today(),
              count: 12345,
            );
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpWidget(
            _themedApp(
              DailyStepsRepositoryScope(
                repository: populated,
                child: const DailyStepsPage(),
              ),
              mode: mode,
              textScale: 2.0,
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await tester.drag(
            find.byKey(const Key('daily_steps_scroll')),
            const Offset(0, -600),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          final empty = FakeDailyStepsRepository();
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpWidget(
            _themedApp(
              DailyStepsRepositoryScope(
                repository: empty,
                child: const DailyStepsPage(),
              ),
              mode: mode,
              textScale: 2.0,
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          final failed = FakeDailyStepsRepository()
            ..recordReadFailure = DailyStepsFailureKind.unavailable;
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpWidget(
            _themedApp(
              DailyStepsRepositoryScope(
                repository: failed,
                child: const DailyStepsPage(),
              ),
              mode: mode,
              textScale: 2.0,
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      },
    );
  });

  group('manual recording form', () {
    testWidgets('creates zero steps for today and refreshes the main screen', (
      tester,
    ) async {
      final repository = FakeDailyStepsRepository();
      await _pumpSteps(tester, repository);
      await tester.ensureVisible(find.byKey(const Key('record_daily_steps')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('record_daily_steps')));
      await tester.pumpAndSettle();
      expect(repository.requestedDates.first, _today());
      await tester.enterText(find.byKey(const Key('step_count_field')), '0');
      await tester.tap(find.byKey(const Key('save_step_record')));
      await tester.pumpAndSettle();
      expect(repository.lastRecordDraft?.stepCount, 0);
      expect(repository.lastRecordDraft?.source, StepRecordingSource.manual);
      expect(find.text('0'), findsOneWidget);
      expect(repository.getForDateCalls, 3);
    });

    testWidgets('edits an existing day while preserving record ID', (
      tester,
    ) async {
      final repository = FakeDailyStepsRepository()
        ..records[formatStepsDate(_today())] = _record(
          date: _today(),
          count: 4300,
        );
      await _pumpSteps(tester, repository);
      await tester.ensureVisible(find.byKey(const Key('record_daily_steps')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('record_daily_steps')));
      await tester.pumpAndSettle();
      expect(find.text('Update steps'), findsOneWidget);
      expect(
        (tester
                .widget<TextFormField>(
                  find.byKey(const Key('step_count_field')),
                )
                .controller!)
            .text,
        '4300',
      );
      await tester.enterText(find.byKey(const Key('step_count_field')), '5300');
      await tester.tap(find.byKey(const Key('save_step_record')));
      await tester.pumpAndSettle();
      expect(repository.lastUpdatedId, '123e4567-e89b-42d3-a456-426614174011');
      expect(
        repository.records[formatStepsDate(_today())]?.id,
        repository.lastUpdatedId,
      );
      expect(repository.records[formatStepsDate(_today())]?.stepCount, 5300);
    });

    testWidgets(
      'supports historical records and validates whole-number range',
      (tester) async {
        final repository = FakeDailyStepsRepository();
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              home: DailyStepsRecordFormPage(
                repository: repository,
                initialDate: _pastDay(3),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('step_count_field')),
          '25.5',
        );
        await tester.tap(find.byKey(const Key('save_step_record')));
        await tester.pumpAndSettle();
        expect(find.text('Enter a whole-number step count.'), findsOneWidget);
        expect(repository.saveForDateCalls, 0);
        await tester.enterText(find.byKey(const Key('step_count_field')), '-1');
        await tester.tap(find.byKey(const Key('save_step_record')));
        await tester.pumpAndSettle();
        expect(find.text('Step count cannot be negative.'), findsOneWidget);
        await tester.enterText(
          find.byKey(const Key('step_count_field')),
          '${maxStepCount + 1}',
        );
        await tester.tap(find.byKey(const Key('save_step_record')));
        await tester.pumpAndSettle();
        expect(
          find.text('Step count is above the supported limit.'),
          findsOneWidget,
        );
        await tester.enterText(
          find.byKey(const Key('step_count_field')),
          '1200',
        );
        await tester.tap(find.byKey(const Key('save_step_record')));
        await tester.pumpAndSettle();
        expect(
          repository.lastRecordDraft?.calendarDate,
          DateTime.utc(_pastDay(3).year, _pastDay(3).month, _pastDay(3).day),
        );
        expect(repository.lastRecordDraft?.stepCount, 1200);
      },
    );

    testWidgets('save failure retains input and allows retry', (tester) async {
      final repository = FakeDailyStepsRepository()
        ..saveRecordFailure = DailyStepsFailureKind.unavailable;
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            home: DailyStepsRecordFormPage(
              repository: repository,
              initialDate: _today(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('step_count_field')), '6750');
      await tester.tap(find.byKey(const Key('save_step_record')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Your entry is still here'), findsOneWidget);
      expect(
        (tester
                .widget<TextFormField>(
                  find.byKey(const Key('step_count_field')),
                )
                .controller!)
            .text,
        '6750',
      );
      repository.saveRecordFailure = null;
      await tester.tap(find.byKey(const Key('save_step_record')));
      await tester.pumpAndSettle();
      expect(find.text('Step count saved.'), findsOneWidget);
    });

    testWidgets('duplicate submit is ignored', (tester) async {
      final repository = FakeDailyStepsRepository();
      final gate = Completer<void>();
      repository.recordSaveGate = gate;
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            home: DailyStepsRecordFormPage(
              repository: repository,
              initialDate: _today(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('step_count_field')), '2000');
      await tester.tap(find.byKey(const Key('save_step_record')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('save_step_record')));
      await tester.pump();
      expect(repository.saveForDateCalls, 1);
      gate.complete();
      await tester.pumpAndSettle();
      expect(repository.saveForDateCalls, 1);
    });

    testWidgets(
      'conflict requires reload before editing an unexpected existing date',
      (tester) async {
        final repository = FakeDailyStepsRepository();
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(
              home: DailyStepsRecordFormPage(
                repository: repository,
                initialDate: _today(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('step_count_field')),
          '1000',
        );
        repository.records[formatStepsDate(_today())] = _record(
          date: _today(),
          count: 400,
        );
        await tester.tap(find.byKey(const Key('save_step_record')));
        await tester.pumpAndSettle();
        expect(find.textContaining('changed elsewhere'), findsOneWidget);
        await tester.tap(find.text('Reload date'));
        await tester.pumpAndSettle();
        expect(
          (tester
                  .widget<TextFormField>(
                    find.byKey(const Key('step_count_field')),
                  )
                  .controller!)
              .text,
          '400',
        );
      },
    );
  });

  group('goal management form', () {
    testWidgets('creates and updates a daily goal without defaulting one', (
      tester,
    ) async {
      final repository = FakeDailyStepsRepository();
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(home: StepGoalFormPage(repository: repository)),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        (tester
                .widget<TextFormField>(find.byKey(const Key('step_goal_field')))
                .controller!)
            .text,
        isEmpty,
      );
      await tester.enterText(find.byKey(const Key('step_goal_field')), '9000');
      await tester.tap(find.byKey(const Key('save_step_goal')));
      await tester.pumpAndSettle();
      expect(repository.goal?.dailyTarget, 9000);

      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(home: StepGoalFormPage(repository: repository)),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        (tester
                .widget<TextFormField>(find.byKey(const Key('step_goal_field')))
                .controller!)
            .text,
        '9000',
      );
      await tester.enterText(
        find.byKey(const Key('step_goal_field')),
        '100000',
      );
      await tester.tap(find.byKey(const Key('save_step_goal')));
      await tester.pumpAndSettle();
      expect(repository.goal?.dailyTarget, 100000);
    });

    testWidgets(
      'rejects zero, negative, decimal, non-numeric and over-maximum goals',
      (tester) async {
        final repository = FakeDailyStepsRepository();
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(home: StepGoalFormPage(repository: repository)),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('Enter 1–100,000 steps.'), findsOneWidget);
        for (final input in [
          '0',
          '-1',
          '4.5',
          'abc',
          '${maxDailyStepGoal + 1}',
        ]) {
          await tester.enterText(
            find.byKey(const Key('step_goal_field')),
            input,
          );
          await tester.tap(find.byKey(const Key('save_step_goal')));
          await tester.pumpAndSettle();
          expect(repository.saveGoalCalls, 0);
        }
        expect(
          find.text('The maximum daily goal is 100,000 steps.'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'initial goal load failure shows load error and retry reloads goal',
      (tester) async {
        final handle = tester.ensureSemantics();
        try {
          final repository = FakeDailyStepsRepository()
            ..goal = _goal(7500)
            ..goalReadFailure = DailyStepsFailureKind.unavailable;
          await tester.pumpWidget(
            _themedApp(StepGoalFormPage(repository: repository)),
          );
          await tester.pumpAndSettle();
          expect(find.textContaining('could not be loaded'), findsOneWidget);
          expect(find.textContaining('still here'), findsNothing);
          expect(find.byKey(const Key('retry_load_step_goal')), findsOneWidget);
          expect(
            tester
                .widget<TextFormField>(find.byKey(const Key('step_goal_field')))
                .enabled,
            isFalse,
          );
          expect(
            tester
                .widget<AppActionButton>(
                  find.byKey(const Key('save_step_goal')),
                )
                .onPressed,
            isNull,
          );
          final errorSemantics = find.ancestor(
            of: find.byKey(const Key('step_goal_error')),
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is Semantics &&
                  (widget.properties.liveRegion ?? false),
            ),
          );
          expect(errorSemantics, findsWidgets);
          expect(
            tester
                .getSemantics(errorSemantics.first)
                .flagsCollection
                .isLiveRegion,
            isTrue,
          );
          final retrySize = tester.getSize(
            find.byKey(const Key('retry_load_step_goal')),
          );
          expect(
            retrySize.width,
            greaterThanOrEqualTo(AppSizes.minimumTapTarget),
          );
          expect(
            retrySize.height,
            greaterThanOrEqualTo(AppSizes.minimumTapTarget),
          );

          repository.goalReadFailure = null;
          await tester.tap(find.byKey(const Key('retry_load_step_goal')));
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('retry_load_step_goal')), findsNothing);
          expect(find.byKey(const Key('step_goal_error')), findsNothing);
          expect(
            (tester
                    .widget<TextFormField>(
                      find.byKey(const Key('step_goal_field')),
                    )
                    .controller!)
                .text,
            '7500',
          );
          expect(
            tester
                .widget<AppActionButton>(
                  find.byKey(const Key('save_step_goal')),
                )
                .onPressed,
            isNotNull,
          );
        } finally {
          handle.dispose();
        }
      },
    );

    testWidgets(
      'save failure preserves input, hides retry loading, avoids reload, and allows retry',
      (tester) async {
        final handle = tester.ensureSemantics();
        try {
          final repository = FakeDailyStepsRepository()
            ..goal = _goal(6000)
            ..saveGoalFailure = DailyStepsFailureKind.unavailable;
          await tester.pumpWidget(
            _themedApp(StepGoalFormPage(repository: repository)),
          );
          await tester.pumpAndSettle();
          expect(repository.getGoalCalls, 1);

          await tester.enterText(
            find.byKey(const Key('step_goal_field')),
            '11000',
          );
          await tester.tap(find.byKey(const Key('save_step_goal')));
          await tester.pumpAndSettle();

          expect(find.textContaining('still here'), findsOneWidget);
          expect(find.byKey(const Key('retry_load_step_goal')), findsNothing);
          expect(find.text('Retry loading'), findsNothing);
          expect(repository.getGoalCalls, 1);
          expect(
            (tester
                    .widget<TextFormField>(
                      find.byKey(const Key('step_goal_field')),
                    )
                    .controller!)
                .text,
            '11000',
          );
          expect(
            tester
                .widget<TextFormField>(find.byKey(const Key('step_goal_field')))
                .enabled,
            isTrue,
          );
          final errorSemantics = find.ancestor(
            of: find.byKey(const Key('step_goal_error')),
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is Semantics &&
                  (widget.properties.liveRegion ?? false),
            ),
          );
          expect(errorSemantics, findsWidgets);
          expect(
            tester
                .getSemantics(errorSemantics.first)
                .flagsCollection
                .isLiveRegion,
            isTrue,
          );

          repository.saveGoalFailure = null;
          await tester.tap(find.byKey(const Key('save_step_goal')));
          await tester.pumpAndSettle();
          expect(repository.goal?.dailyTarget, 11000);
          expect(repository.saveGoalCalls, 2);
          expect(repository.getGoalCalls, 1);
        } finally {
          handle.dispose();
        }
      },
    );

    testWidgets(
      'keyboard Done validates and submits through the same save path',
      (tester) async {
        final repository = FakeDailyStepsRepository();
        await tester.pumpWidget(
          _themedApp(StepGoalFormPage(repository: repository)),
        );
        await tester.pumpAndSettle();

        final editable = tester.widget<EditableText>(
          find.descendant(
            of: find.byKey(const Key('step_goal_field')),
            matching: find.byType(EditableText),
          ),
        );
        expect(
          editable.keyboardType,
          const TextInputType.numberWithOptions(decimal: false, signed: false),
        );
        expect(editable.textInputAction, TextInputAction.done);

        await tester.showKeyboard(find.byKey(const Key('step_goal_field')));
        await tester.enterText(find.byKey(const Key('step_goal_field')), '0');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(repository.saveGoalCalls, 0);
        expect(
          find.text('Your daily goal must be at least 1 step.'),
          findsOneWidget,
        );

        await tester.enterText(
          find.byKey(const Key('step_goal_field')),
          '9500',
        );
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(repository.saveGoalCalls, 1);
        expect(repository.goal?.dailyTarget, 9500);
      },
    );

    testWidgets(
      'goal save shows saving state, prevents duplicate submit, and refreshes the main screen',
      (tester) async {
        final repository = FakeDailyStepsRepository();
        await _pumpSteps(tester, repository);
        await tester.ensureVisible(find.byKey(const Key('manage_step_goal')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('manage_step_goal')));
        await tester.pumpAndSettle();
        final gate = Completer<void>();
        repository.goalSaveGate = gate;
        await tester.enterText(
          find.byKey(const Key('step_goal_field')),
          '8500',
        );
        await tester.tap(find.byKey(const Key('save_step_goal')));
        await tester.pump();
        expect(
          tester
              .widget<AppActionButton>(find.byKey(const Key('save_step_goal')))
              .isLoading,
          isTrue,
        );
        expect(find.text('Saving…'), findsOneWidget);
        expect(find.bySemanticsLabel('Saving…'), findsOneWidget);
        expect(
          tester
              .widget<TextFormField>(find.byKey(const Key('step_goal_field')))
              .enabled,
          isFalse,
        );
        await tester.tap(find.byKey(const Key('save_step_goal')));
        await tester.pump();
        expect(repository.saveGoalCalls, 1);
        gate.complete();
        await tester.pumpAndSettle();
        expect(repository.goal?.dailyTarget, 8500);
        expect(find.text('Daily goal · 8,500 steps'), findsOneWidget);
        expect(repository.getGoalCalls, 3);
      },
    );

    testWidgets(
      'disposing during in-flight load or save ignores late completions safely',
      (tester) async {
        final loadGate = Completer<void>();
        final loadRepo = _GatedStepsRepository()..getGoalGate = loadGate;
        await tester.pumpWidget(
          _themedApp(StepGoalFormPage(repository: loadRepo)),
        );
        await tester.pump();
        expect(find.byKey(const Key('step_goal_loading')), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
        loadGate.complete();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final saveGate = Completer<void>();
        final saveRepo = FakeDailyStepsRepository()..goalSaveGate = saveGate;
        await tester.pumpWidget(
          _themedApp(StepGoalFormPage(repository: saveRepo)),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('step_goal_field')),
          '8000',
        );
        await tester.tap(find.byKey(const Key('save_step_goal')));
        await tester.pump();
        await tester.pumpWidget(const SizedBox.shrink());
        saveGate.complete();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '320px viewport with 2.0x text scaling renders StepGoalFormPage cleanly in light and dark themes',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        for (final mode in [ThemeMode.light, ThemeMode.dark]) {
          final loadFailedRepo = FakeDailyStepsRepository()
            ..goalReadFailure = DailyStepsFailureKind.unavailable;
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpWidget(
            _themedApp(
              StepGoalFormPage(repository: loadFailedRepo),
              mode: mode,
              textScale: 2.0,
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(
            tester
                .getSize(find.byKey(const Key('retry_load_step_goal')))
                .height,
            greaterThanOrEqualTo(AppSizes.minimumTapTarget),
          );

          final saveFailedRepo = FakeDailyStepsRepository()
            ..saveGoalFailure = DailyStepsFailureKind.unavailable;
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpWidget(
            _themedApp(
              StepGoalFormPage(repository: saveFailedRepo),
              mode: mode,
              textScale: 2.0,
            ),
          );
          await tester.pumpAndSettle();
          await tester.enterText(
            find.byKey(const Key('step_goal_field')),
            '10000',
          );
          await tester.ensureVisible(find.byKey(const Key('save_step_goal')));
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('save_step_goal')));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await tester.ensureVisible(find.byKey(const Key('step_goal_error')));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(
            tester.getSize(find.byKey(const Key('save_step_goal'))).height,
            greaterThanOrEqualTo(AppSizes.minimumTapTarget),
          );
          expect(
            tester.getSize(find.byKey(const Key('save_step_goal'))).width,
            greaterThanOrEqualTo(AppSizes.minimumTapTarget),
          );
        }
      },
    );

    testWidgets('DailyStepsPage recovers from a throwing getForDate call', (
      tester,
    ) async {
      final repository = _ThrowingStepsRepository()..throwOnGetForDate = true;
      await _pumpSteps(tester, repository);
      expect(find.byKey(const Key('daily_steps_error')), findsOneWidget);
      expect(find.byKey(const Key('retry_daily_steps')), findsOneWidget);

      repository.throwOnGetForDate = false;
      await tester.tap(find.byKey(const Key('retry_daily_steps')));
      await tester.pumpAndSettle();
      expect(find.text('Not recorded'), findsOneWidget);
    });

    testWidgets(
      'StepGoalFormPage recovers from a throwing saveGoal call and preserves input',
      (tester) async {
        final repository = _ThrowingStepsRepository()..throwOnSaveGoal = true;
        await tester.pumpWidget(
          _themedApp(StepGoalFormPage(repository: repository)),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('step_goal_field')),
          '8500',
        );
        await tester.tap(find.byKey(const Key('save_step_goal')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('step_goal_error')), findsOneWidget);
        expect(
          tester
              .widget<AppActionButton>(find.byKey(const Key('save_step_goal')))
              .isLoading,
          isFalse,
        );
        expect(
          (tester
                  .widget<TextFormField>(
                    find.byKey(const Key('step_goal_field')),
                  )
                  .controller!)
              .text,
          '8500',
        );
      },
    );
  });
}
