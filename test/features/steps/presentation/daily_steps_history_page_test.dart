import 'dart:async';

import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/features/steps/domain/daily_step_record.dart';
import 'package:fittrack/features/steps/domain/daily_steps_values.dart';
import 'package:fittrack/features/steps/domain/daily_steps_repository.dart';
import 'package:fittrack/features/steps/presentation/daily_steps_history_page.dart';
import 'package:fittrack/features/steps/presentation/daily_steps_record_form_page.dart';
import 'package:fittrack/features/steps/presentation/step_record_details_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_daily_steps_repository.dart';

DateTime _today() {
  final now = DateTime.now();
  return DateTime.utc(now.year, now.month, now.day);
}

DailyStepRecord _record(
  DateTime date,
  int steps, {
  int id = 0,
  StepRecordingSource source = StepRecordingSource.manual,
}) => DailyStepRecord(
  id: '123e4567-e89b-42d3-a456-426614174${id.toString().padLeft(3, '0')}',
  ownerUserId: fakeStepsOwner,
  calendarDate: date,
  stepCount: steps,
  source: source,
  createdAt: DateTime.utc(2026, 1, 1),
  updatedAt: DateTime.utc(2026, 1, 1),
);

Widget _reducedMotionApp(Widget app) => FitTrackMotionScope(
  config: const FitTrackMotionConfig(reducedMotion: true),
  child: app,
);

Future<void> _pumpHistory(
  WidgetTester tester,
  FakeDailyStepsRepository repository,
) async {
  await tester.pumpWidget(
    _reducedMotionApp(
      MaterialApp(home: DailyStepsHistoryPage(repository: repository)),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('Daily Steps history', () {
    testWidgets('loads newest first with bounded exclusive cursor pages', (
      tester,
    ) async {
      final repository = FakeDailyStepsRepository();
      for (var offset = 0; offset < 35; offset++) {
        final date = _today().subtract(Duration(days: offset));
        repository.records[formatStepsDate(date)] = _record(
          date,
          offset == 0 ? 0 : 1000 + offset,
          id: offset,
        );
      }
      await _pumpHistory(tester, repository);
      expect(repository.listCalls, 1);
      expect(
        repository.requestedRanges.single.$1,
        _today().subtract(const Duration(days: 29)),
      );
      expect(repository.requestedRanges.single.$2, _today());
      expect(repository.records.values.length, 35);
      expect(find.text('0 steps'), findsOneWidget);
      expect(find.text('Manual entry'), findsWidgets);
      for (var id = 0; id < 30; id++) {
        expect(
          find.byKey(
            Key(
              'step_history_record_123e4567-e89b-42d3-a456-426614174${id.toString().padLeft(3, '0')}',
            ),
          ),
          findsOneWidget,
        );
      }
      expect(find.byKey(const Key('step_history_load_more')), findsNothing);

      await tester.tap(find.byKey(const Key('step_history_range_allHistory')));
      await tester.pumpAndSettle();
      expect(repository.listCalls, 2);
      expect(repository.requestedRanges.last.$1, earliestStepsCalendarDate);
      expect(repository.requestedRanges.last.$1.year, 1);
      await tester.scrollUntilVisible(
        find.byKey(const Key('step_history_load_more')),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      final pageGate = Completer<void>();
      repository.listGatesByCall[3] = pageGate;
      await tester.tap(find.byKey(const Key('step_history_load_more')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('step_history_load_more')));
      await tester.pump();
      expect(repository.listCalls, 3);
      pageGate.complete();
      await tester.pumpAndSettle();
      expect(repository.listCalls, 3);
      expect(repository.requestedCursors.last, isNotNull);
      expect(
        repository.requestedCursors.last,
        _today().subtract(const Duration(days: 29)),
      );
      expect(find.byKey(const Key('step_history_load_more')), findsNothing);
      for (var id = 0; id < 35; id++) {
        expect(
          find.byKey(
            Key(
              'step_history_record_123e4567-e89b-42d3-a456-426614174${id.toString().padLeft(3, '0')}',
            ),
          ),
          findsOneWidget,
        );
      }
      await tester.scrollUntilVisible(
        find.byKey(
          const Key('step_history_record_123e4567-e89b-42d3-a456-426614174034'),
        ),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.byKey(
          const Key('step_history_record_123e4567-e89b-42d3-a456-426614174034'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('range and source filters preserve local calendar bounds', (
      tester,
    ) async {
      final repository = FakeDailyStepsRepository();
      for (final item in [
        (_today(), 10, 0, StepRecordingSource.manual),
        (
          _today().subtract(const Duration(days: 10)),
          20,
          1,
          StepRecordingSource.device,
        ),
        (
          _today().subtract(const Duration(days: 40)),
          30,
          2,
          StepRecordingSource.manual,
        ),
      ]) {
        repository.records[formatStepsDate(item.$1)] = _record(
          item.$1,
          item.$2,
          id: item.$3,
          source: item.$4,
        );
      }
      await _pumpHistory(tester, repository);
      expect(find.text('10 steps'), findsOneWidget);
      expect(find.text('20 steps'), findsOneWidget);
      expect(find.text('30 steps'), findsNothing);

      await tester.tap(find.byKey(const Key('step_history_range_sevenDays')));
      await tester.pumpAndSettle();
      expect(
        repository.requestedRanges.last.$1,
        _today().subtract(const Duration(days: 6)),
      );
      expect(repository.requestedRanges.last.$2, _today());
      expect(find.text('20 steps'), findsNothing);

      await tester.tap(find.byKey(const Key('step_history_source_filter')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Manual').last);
      await tester.pumpAndSettle();
      expect(find.text('10 steps'), findsOneWidget);
      expect(find.text('20 steps'), findsNothing);
      await tester.tap(find.byKey(const Key('step_history_range_ninetyDays')));
      await tester.pumpAndSettle();
      expect(
        repository.requestedRanges.last.$1,
        _today().subtract(const Duration(days: 89)),
      );
    });

    testWidgets(
      'Device source filter shows only device records without extra queries or confusing health integration',
      (tester) async {
        final repository = FakeDailyStepsRepository();
        final manualDate = _today();
        final deviceDate = _today().subtract(const Duration(days: 1));
        final healthDate = _today().subtract(const Duration(days: 2));
        repository.records[formatStepsDate(manualDate)] = _record(
          manualDate,
          1100,
          id: 1,
          source: StepRecordingSource.manual,
        );
        repository.records[formatStepsDate(deviceDate)] = _record(
          deviceDate,
          2200,
          id: 2,
          source: StepRecordingSource.device,
        );
        repository.records[formatStepsDate(healthDate)] = _record(
          healthDate,
          3300,
          id: 3,
          source: StepRecordingSource.healthIntegration,
        );

        await _pumpHistory(tester, repository);
        final listCallsAfterLoad = repository.listCalls;

        // All sources includes manual, device, and health integration.
        expect(find.text('1,100 steps'), findsOneWidget);
        expect(find.text('2,200 steps'), findsOneWidget);
        expect(find.text('3,300 steps'), findsOneWidget);
        expect(find.text('Device recorded'), findsOneWidget);

        // Device filter shows only StepRecordingSource.device (excludes manual & healthIntegration).
        await tester.tap(find.byKey(const Key('step_history_source_filter')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Device').last);
        await tester.pumpAndSettle();
        expect(find.text('2,200 steps'), findsOneWidget);
        expect(find.text('1,100 steps'), findsNothing);
        expect(find.text('3,300 steps'), findsNothing);
        expect(repository.listCalls, listCallsAfterLoad);

        // Manual filter excludes device and healthIntegration.
        await tester.tap(find.byKey(const Key('step_history_source_filter')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Manual').last);
        await tester.pumpAndSettle();
        expect(find.text('1,100 steps'), findsOneWidget);
        expect(find.text('2,200 steps'), findsNothing);
        expect(find.text('3,300 steps'), findsNothing);
        expect(repository.listCalls, listCallsAfterLoad);

        // Returning to Device opens details with exact Device source label.
        await tester.tap(find.byKey(const Key('step_history_source_filter')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Device').last);
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(
            const Key(
              'step_history_record_123e4567-e89b-42d3-a456-426614174002',
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(StepRecordDetailsPage), findsOneWidget);
        expect(
          tester
              .widget<Text>(find.byKey(const Key('step_record_details_source')))
              .data,
          'Device',
        );
      },
    );

    testWidgets(
      'Device source filter displays empty filter state when only manual records exist',
      (tester) async {
        final repository = FakeDailyStepsRepository()
          ..records[formatStepsDate(_today())] = _record(
            _today(),
            950,
            id: 10,
            source: StepRecordingSource.manual,
          );
        await _pumpHistory(tester, repository);
        await tester.tap(find.byKey(const Key('step_history_source_filter')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Device').last);
        await tester.pumpAndSettle();
        expect(find.text('950 steps'), findsNothing);
        expect(
          find.text('No saved records match this source filter.'),
          findsOneWidget,
        );
      },
    );

    testWidgets('empty and load failure states are retryable', (tester) async {
      final repository = FakeDailyStepsRepository()
        ..listFailure = DailyStepsFailureKind.unavailable;
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(home: DailyStepsHistoryPage(repository: repository)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('step_history_error')), findsOneWidget);
      repository.listFailure = null;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('No step records in this date range.'), findsOneWidget);
    });

    testWidgets(
      'loading state and stale filter requests cannot replace latest results',
      (tester) async {
        final repository = FakeDailyStepsRepository();
        final gate = Completer<void>();
        repository.listGate = gate;
        await tester.pumpWidget(
          _reducedMotionApp(
            MaterialApp(home: DailyStepsHistoryPage(repository: repository)),
          ),
        );
        await tester.pump();
        expect(find.byKey(const Key('step_history_loading')), findsOneWidget);
        await tester.tap(find.byKey(const Key('step_history_range_sevenDays')));
        await tester.pump();
        expect(repository.listCalls, 2);
        gate.complete();
        await tester.pumpAndSettle();
        expect(
          repository.requestedRanges.last.$1,
          _today().subtract(const Duration(days: 6)),
        );
        expect(
          find.text('No step records in this date range.'),
          findsOneWidget,
        );
      },
    );

    testWidgets('detail supports edit and returns refreshed history', (
      tester,
    ) async {
      final repository = FakeDailyStepsRepository()
        ..records[formatStepsDate(_today())] = _record(_today(), 1200);
      await _pumpHistory(tester, repository);
      await tester.tap(
        find.byKey(
          const Key('step_history_record_123e4567-e89b-42d3-a456-426614174000'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(StepRecordDetailsPage), findsOneWidget);
      expect(find.text('1,200 steps'), findsOneWidget);
      expect(find.text('Manual'), findsOneWidget);

      await tester.tap(find.byKey(const Key('edit_step_record_button')));
      await tester.pumpAndSettle();
      expect(find.text('Update steps'), findsOneWidget);
      expect(
        tester
            .widget<OutlinedButton>(find.byKey(const Key('step_record_date')))
            .onPressed,
        isNull,
      );
      await tester.enterText(find.byKey(const Key('step_count_field')), '2400');
      await tester.tap(find.byKey(const Key('save_step_record')));
      await tester.pumpAndSettle();
      expect(find.text('2,400 steps'), findsOneWidget);
      expect(repository.records[formatStepsDate(_today())]?.stepCount, 2400);
    });

    testWidgets('delete confirmation removes the entry and refreshes history', (
      tester,
    ) async {
      final repository = FakeDailyStepsRepository()
        ..records[formatStepsDate(_today())] = _record(_today(), 0);
      await _pumpHistory(tester, repository);
      await tester.tap(
        find.byKey(
          const Key('step_history_record_123e4567-e89b-42d3-a456-426614174000'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('delete_step_history_record')));
      await tester.pumpAndSettle();
      expect(find.text('Delete step record?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(repository.records, isEmpty);
      expect(find.text('No step records in this date range.'), findsOneWidget);
    });

    testWidgets('already-deleted detail refreshes history safely', (
      tester,
    ) async {
      final repository = FakeDailyStepsRepository()
        ..records[formatStepsDate(_today())] = _record(_today(), 1200);
      await _pumpHistory(tester, repository);
      await tester.tap(
        find.byKey(
          const Key('step_history_record_123e4567-e89b-42d3-a456-426614174000'),
        ),
      );
      await tester.pumpAndSettle();
      repository.records.clear();
      await tester.tap(find.byKey(const Key('delete_step_history_record')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(find.byType(StepRecordDetailsPage), findsNothing);
      expect(find.text('No step records in this date range.'), findsOneWidget);
      expect(
        find.text('This record changed or was removed. History refreshed.'),
        findsOneWidget,
      );
    });

    testWidgets(
      'stale delete does not remove a record changed after details loaded',
      (tester) async {
        final repository = FakeDailyStepsRepository()
          ..records[formatStepsDate(_today())] = _record(_today(), 1200);
        await _pumpHistory(tester, repository);
        const id = '123e4567-e89b-42d3-a456-426614174000';
        await tester.tap(find.byKey(const Key('step_history_record_$id')));
        await tester.pumpAndSettle();
        repository.records[formatStepsDate(_today())] = DailyStepRecord(
          id: id,
          ownerUserId: fakeStepsOwner,
          calendarDate: _today(),
          stepCount: 2500,
          source: StepRecordingSource.manual,
          createdAt: DateTime.utc(2026, 1, 1),
          updatedAt: DateTime.utc(2026, 2, 1),
        );
        await tester.tap(find.byKey(const Key('delete_step_history_record')));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
        await tester.pumpAndSettle();
        expect(repository.records[formatStepsDate(_today())]?.stepCount, 2500);
        expect(find.text('2,500 steps'), findsOneWidget);
        expect(
          find.text('This record changed or was removed. History refreshed.'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'source labels and zero-step entry remain explicit in details',
      (tester) async {
        final repository = FakeDailyStepsRepository()
          ..records[formatStepsDate(_today())] = _record(_today(), 0);
        await _pumpHistory(tester, repository);
        await tester.tap(
          find.byKey(
            const Key(
              'step_history_record_123e4567-e89b-42d3-a456-426614174000',
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('This is a saved zero-step entry.'), findsOneWidget);
        expect(
          find.byKey(const Key('step_record_details_source')),
          findsOneWidget,
        );
      },
    );

    testWidgets('supports dark theme and a narrow scrollable layout', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repository = FakeDailyStepsRepository();
      for (var i = 0; i < 35; i++) {
        final date = _today().subtract(Duration(days: i));
        repository.records[formatStepsDate(date)] = _record(date, i, id: i);
      }
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            theme: ThemeData(
              colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
            ),
            darkTheme: ThemeData.dark(useMaterial3: true),
            themeMode: ThemeMode.dark,
            home: DailyStepsHistoryPage(repository: repository),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('step_history_list')), findsOneWidget);
      await tester.tap(find.byKey(const Key('step_history_range_allHistory')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('step_history_load_more')),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets(
    'editing a deleted history row never silently creates a replacement',
    (tester) async {
      final repository = FakeDailyStepsRepository();
      await tester.pumpWidget(
        _reducedMotionApp(
          MaterialApp(
            home: DailyStepsRecordFormPage(
              repository: repository,
              initialDate: _today(),
              requireExistingRecord: true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining('This saved record was removed'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('save_step_record')))
            .onPressed,
        isNull,
      );
      expect(repository.saveForDateCalls, 0);
    },
  );
}
