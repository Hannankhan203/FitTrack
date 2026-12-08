import 'dart:async';

import 'package:fittrack/features/home/presentation/home_page.dart';
import 'package:fittrack/features/steps/domain/daily_step_record.dart';
import 'package:fittrack/features/steps/domain/daily_steps_values.dart';
import 'package:fittrack/features/steps/domain/daily_steps_repository.dart';
import 'package:fittrack/features/steps/domain/step_goal.dart';
import 'package:fittrack/features/steps/presentation/daily_steps_page.dart';
import 'package:fittrack/features/steps/presentation/daily_steps_record_form_page.dart';
import 'package:fittrack/features/steps/presentation/daily_steps_repository_scope.dart';
import 'package:fittrack/features/steps/presentation/step_goal_form_page.dart';
import 'package:fittrack/features/steps/presentation/step_history_placeholder_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_daily_steps_repository.dart';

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
    MaterialApp(
      home: DailyStepsRepositoryScope(
        repository: repository,
        child: const DailyStepsPage(),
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
        expect(find.textContaining('7500 steps remaining'), findsOneWidget);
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
        expect(find.text('Daily goal · 7000 steps'), findsOneWidget);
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
        const MaterialApp(
          home: DailyStepsRepositoryScope(
            repository: null,
            child: DailyStepsPage(),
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
          MaterialApp(
            home: Scaffold(
              body: DailyStepsRepositoryScope(
                repository: repository,
                child: const HomePage(),
              ),
            ),
          ),
        );
        expect(
          find.text('A stronger routine,\nbuilt around you.'),
          findsOneWidget,
        );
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
        await tester.pumpWidget(const MaterialApp(home: HomePage()));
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
        expect(find.byType(StepHistoryPlaceholderPage), findsOneWidget);
        expect(
          find.text('Your saved daily records will appear here.'),
          findsOneWidget,
        );
      },
    );
  });

  group('manual recording form', () {
    testWidgets('creates zero steps for today and refreshes the main screen', (
      tester,
    ) async {
      final repository = FakeDailyStepsRepository();
      await _pumpSteps(tester, repository);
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
          MaterialApp(
            home: DailyStepsRecordFormPage(
              repository: repository,
              initialDate: _pastDay(3),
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
        MaterialApp(
          home: DailyStepsRecordFormPage(
            repository: repository,
            initialDate: _today(),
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
        MaterialApp(
          home: DailyStepsRecordFormPage(
            repository: repository,
            initialDate: _today(),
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
          MaterialApp(
            home: DailyStepsRecordFormPage(
              repository: repository,
              initialDate: _today(),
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
        MaterialApp(home: StepGoalFormPage(repository: repository)),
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
        MaterialApp(home: StepGoalFormPage(repository: repository)),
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
          MaterialApp(home: StepGoalFormPage(repository: repository)),
        );
        await tester.pumpAndSettle();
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
          find.text('The maximum daily goal is 100000 steps.'),
          findsOneWidget,
        );
      },
    );

    testWidgets('goal failure keeps value for retry', (tester) async {
      final repository = FakeDailyStepsRepository()
        ..saveGoalFailure = DailyStepsFailureKind.unavailable;
      await tester.pumpWidget(
        MaterialApp(home: StepGoalFormPage(repository: repository)),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('step_goal_field')), '11000');
      await tester.tap(find.byKey(const Key('save_step_goal')));
      await tester.pumpAndSettle();
      expect(find.textContaining('still here'), findsOneWidget);
      expect(
        (tester
                .widget<TextFormField>(find.byKey(const Key('step_goal_field')))
                .controller!)
            .text,
        '11000',
      );
      repository.saveGoalFailure = null;
      await tester.tap(find.byKey(const Key('save_step_goal')));
      await tester.pumpAndSettle();
      expect(repository.goal?.dailyTarget, 11000);
    });

    testWidgets(
      'goal save cannot overlap and success refreshes the main screen',
      (tester) async {
        final repository = FakeDailyStepsRepository();
        await _pumpSteps(tester, repository);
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
        await tester.tap(find.byKey(const Key('save_step_goal')));
        await tester.pump();
        expect(repository.saveGoalCalls, 1);
        gate.complete();
        await tester.pumpAndSettle();
        expect(repository.goal?.dailyTarget, 8500);
        expect(find.text('Daily goal · 8500 steps'), findsOneWidget);
        expect(repository.getGoalCalls, 3);
      },
    );
  });
}
