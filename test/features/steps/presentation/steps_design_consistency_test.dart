import 'package:fittrack/core/constants/app_spacing.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_iconography.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/steps/domain/daily_step_record.dart';
import 'package:fittrack/features/steps/domain/daily_steps_repository.dart';
import 'package:fittrack/features/steps/domain/daily_steps_values.dart';
import 'package:fittrack/features/steps/domain/step_goal.dart';
import 'package:fittrack/features/steps/presentation/daily_steps_history_page.dart';
import 'package:fittrack/features/steps/presentation/daily_steps_page.dart';
import 'package:fittrack/features/steps/presentation/daily_steps_record_form_page.dart';
import 'package:fittrack/features/steps/presentation/step_goal_form_page.dart';
import 'package:fittrack/features/steps/presentation/step_record_details_page.dart';
import 'package:fittrack/shared/widgets/app_action_button.dart';
import 'package:fittrack/shared/widgets/app_card.dart';
import 'package:fittrack/shared/widgets/section_header.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_daily_steps_repository.dart';

DateTime _today() {
  final now = DateTime.now();
  return DateTime.utc(now.year, now.month, now.day);
}

DailyStepRecord _record(DateTime date, int steps, {int id = 0}) =>
    DailyStepRecord(
      id: '123e4567-e89b-42d3-a456-300000000${id.toString().padLeft(3, '0')}',
      ownerUserId: fakeStepsOwner,
      calendarDate: date,
      stepCount: steps,
      source: StepRecordingSource.manual,
      createdAt: DateTime.utc(2026, 12, 1),
      updatedAt: DateTime.utc(2026, 12, 1),
    );

Widget _reducedMotionApp(Widget app) => FitTrackMotionScope(
  config: const FitTrackMotionConfig(reducedMotion: true),
  child: app,
);

void main() {
  group('Daily Steps design consistency', () {
    testWidgets(
      'DailyStepsPage and StepGoalFormPage render with design tokens at 320px 2.0x in light and dark themes',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 640);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final repo = FakeDailyStepsRepository()
          ..records[formatStepsDate(_today())] = _record(_today(), 10500)
          ..goal = StepGoal(
            userId: fakeStepsOwner,
            dailyTarget: 10000,
            createdAt: DateTime.utc(2026, 12, 1),
            updatedAt: DateTime.utc(2026, 12, 1),
          );

        for (final theme in [AppTheme.light, AppTheme.dark]) {
          await tester.pumpWidget(
            _reducedMotionApp(
              MaterialApp(
                theme: theme,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: const TextScaler.linear(2.0)),
                  child: child!,
                ),
                home: DailyStepsPage(repository: repo),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final goalText = tester.widget<Text>(
            find.byKey(const Key('daily_steps_goal')),
          );
          expect(
            goalText.style?.fontFeatures,
            contains(const FontFeature.tabularFigures()),
          );
          expect(find.byType(AppCard), findsWidgets);
          expect(tester.takeException(), isNull);

          await tester.pumpWidget(
            _reducedMotionApp(
              MaterialApp(
                theme: theme,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: const TextScaler.linear(2.0)),
                  child: child!,
                ),
                home: StepGoalFormPage(repository: repo),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.byType(SectionHeader), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'DailyStepsHistoryPage uses SectionHeader, AppCard records, distinct zero-step styling, and live-region error cards',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 640);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final semantics = tester.ensureSemantics();
        try {
          final today = _today();
          final yesterday = today.subtract(const Duration(days: 1));
          final repo = FakeDailyStepsRepository()
            ..records[formatStepsDate(today)] = _record(today, 0, id: 1)
            ..records[formatStepsDate(yesterday)] = _record(
              yesterday,
              8400,
              id: 2,
            );

          for (final theme in [AppTheme.light, AppTheme.dark]) {
            await tester.pumpWidget(
              _reducedMotionApp(
                MaterialApp(
                  theme: theme,
                  builder: (context, child) => MediaQuery(
                    data: MediaQuery.of(context)
                        .copyWith(textScaler: const TextScaler.linear(2.0)),
                    child: child!,
                  ),
                  home: DailyStepsHistoryPage(repository: repo),
                ),
              ),
            );
            await tester.pumpAndSettle();

            expect(find.byType(SectionHeader), findsWidgets);
            expect(find.byType(AppCard), findsWidgets);
            expect(find.byIcon(Icons.do_not_step_outlined), findsOneWidget);

            final expectedRecords = [
              (
                id: '123e4567-e89b-42d3-a456-300000000001',
                date: today,
                countText: '0 steps',
                color: theme.colorScheme.onSurfaceVariant,
              ),
              (
                id: '123e4567-e89b-42d3-a456-300000000002',
                date: yesterday,
                countText: '8,400 steps',
                color: theme.colorScheme.primary,
              ),
            ];

            for (final record in expectedRecords) {
              final recordFinder = find.byKey(
                Key('step_history_record_${record.id}'),
              );
              final countFinder = find.byKey(
                Key('step_history_count_${record.id}'),
              );
              final sourceFinder = find.descendant(
                of: recordFinder,
                matching: find.text('Manual entry'),
              );

              await tester.ensureVisible(recordFinder);
              await tester.pumpAndSettle();

              final countWidget = tester.widget<Text>(countFinder);
              expect(countWidget.data, record.countText);
              expect(countWidget.style?.color, record.color);
              expect(
                tester.getSize(recordFinder).height,
                greaterThanOrEqualTo(AppSizes.minimumTapTarget),
              );
              expect(
                tester.getRect(countFinder).top,
                greaterThanOrEqualTo(tester.getRect(sourceFinder).bottom - 1.0),
              );

              final localizations = MaterialLocalizations.of(
                tester.element(recordFinder),
              );
              final expectedDate = localizations.formatMediumDate(
                DateTime(record.date.year, record.date.month, record.date.day),
              );
              final data = tester.getSemantics(recordFinder).getSemanticsData();
              expect(data.flagsCollection.isButton, isTrue);
              expect(data.hasAction(SemanticsAction.tap), isTrue);
              expect(data.label, contains(expectedDate));
              expect(data.label, contains('Manual entry'));
              expect(data.label, contains(record.countText));
            }
            expect(tester.takeException(), isNull);
          }

          // Empty and error states use AppCard + live-region error banner.
          final failing = FakeDailyStepsRepository()
            ..listFailure = DailyStepsFailureKind.unavailable;
          await tester.pumpWidget(
            _reducedMotionApp(
              MaterialApp(
                theme: AppTheme.light,
                home: DailyStepsHistoryPage(
                  key: const ValueKey('failing_history'),
                  repository: failing,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('step_history_error')), findsOneWidget);
          expect(
            find.ancestor(
              of: find.byKey(const Key('step_history_error')),
              matching: find.byWidgetPredicate(
                (w) => w is Semantics && w.properties.liveRegion == true,
              ),
            ),
            findsOneWidget,
          );

          failing.listFailure = null;
          final retryFinder = find.text('Retry');
          await tester.ensureVisible(retryFinder);
          await tester.pumpAndSettle();
          await tester.tap(retryFinder);
          await tester.pumpAndSettle();
          expect(
            tester
                .widget<Icon>(find.byIcon(Icons.directions_walk_outlined))
                .size,
            AppIconSizes.emptyState,
          );
        } finally {
          semantics.dispose();
        }
      },
    );

    testWidgets(
      'DailyStepsRecordFormPage and StepRecordDetailsPage use AppCard, preserved button types, and spaced AppActionButtons across themes',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 640);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final today = _today();
        final zeroRecord = _record(today, 0, id: 9);

        for (final theme in [AppTheme.light, AppTheme.dark]) {
          final repo = FakeDailyStepsRepository()
            ..records[formatStepsDate(today)] = zeroRecord;

          await tester.pumpWidget(
            _reducedMotionApp(
              MaterialApp(
                theme: theme,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: const TextScaler.linear(2.0)),
                  child: child!,
                ),
                home: DailyStepsRecordFormPage(
                  repository: repo,
                  initialDate: today,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.byType(AppCard), findsOneWidget);
          expect(find.byType(SectionHeader), findsOneWidget);
          expect(
            find.byWidgetPredicate(
              (w) =>
                  w is OutlinedButton && w.key == const Key('step_record_date'),
            ),
            findsOneWidget,
          );
          expect(
            find.byWidgetPredicate(
              (w) =>
                  w is FilledButton && w.key == const Key('save_step_record'),
            ),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);

          await tester.pumpWidget(
            _reducedMotionApp(
              MaterialApp(
                theme: theme,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: const TextScaler.linear(2.0)),
                  child: child!,
                ),
                home: StepRecordDetailsPage(
                  repository: repo,
                  record: zeroRecord,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.byType(AppCard), findsOneWidget);
          expect(find.byType(SectionHeader), findsOneWidget);
          expect(find.text('This is a saved zero-step entry.'), findsOneWidget);

          final countText = tester.widget<Text>(
            find.byKey(const Key('step_record_details_count')),
          );
          expect(countText.style?.color, theme.colorScheme.onSurfaceVariant);

          final actionButtons = find.byType(AppActionButton);
          expect(actionButtons, findsNWidgets(2));
          final editRect = tester.getRect(actionButtons.at(0));
          final deleteRect = tester.getRect(actionButtons.at(1));
          expect(
            deleteRect.top - editRect.bottom,
            greaterThanOrEqualTo(AppSpacing.sm),
          );
          expect(tester.takeException(), isNull);
        }
      },
    );
  });
}
