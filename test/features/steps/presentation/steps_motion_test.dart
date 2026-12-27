import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fittrack/core/motion/ambient_ticker_controller.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/steps/domain/daily_step_record.dart';
import 'package:fittrack/features/steps/domain/daily_steps_values.dart';
import 'package:fittrack/features/steps/domain/step_goal.dart';
import 'package:fittrack/features/steps/presentation/daily_steps_history_page.dart';
import 'package:fittrack/features/steps/presentation/daily_steps_page.dart';
import 'package:fittrack/core/motion/fit_track_ambient_backdrop.dart';
import 'package:fittrack/core/motion/fit_track_animated_gradient.dart';
import 'package:fittrack/core/motion/fit_track_energy_pulse.dart';
import 'package:fittrack/core/motion/fit_track_flowing_lines.dart';

import '../support/fake_daily_steps_repository.dart';

const _summaryHostKey = Key('daily_steps_summary_motion_host');
const _summaryBackdropKey = Key('daily_steps_summary_motion_backdrop');
const _historyHostKey = Key('steps_history_header_motion_host');
const _historyBackdropKey = Key('steps_history_header_motion_backdrop');

Future<void> _pumpSettleSafe(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump();
}

AmbientTickerController _controllerOf(WidgetTester tester, Key backdropKey) =>
    AmbientMotionScope.maybeControllerOf(
      tester.element(find.byKey(backdropKey)),
    )!;

DateTime _today() {
  final now = DateTime.now();
  return DateTime.utc(now.year, now.month, now.day);
}

DailyStepRecord _stepRecord(DateTime date, int steps, {int id = 1}) =>
    DailyStepRecord(
      id: '123e4567-e89b-42d3-a456-400000000${id.toString().padLeft(3, '0')}',
      ownerUserId: fakeStepsOwner,
      calendarDate: date,
      stepCount: steps,
      source: StepRecordingSource.manual,
      createdAt: DateTime.utc(2026, 12, 1),
      updatedAt: DateTime.utc(2026, 12, 1),
    );

Widget _wrapApp(
  Widget home, {
  ThemeMode themeMode = ThemeMode.light,
  FitTrackMotionConfig? motionConfig,
  double textScale = 1.0,
}) {
  Widget wrapped = home;
  if (motionConfig != null) {
    wrapped = FitTrackMotionScope(config: motionConfig, child: wrapped);
  }
  return MaterialApp(
    theme: AppTheme.light,
    darkTheme: AppTheme.dark,
    themeMode: themeMode,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: child ?? const SizedBox.shrink(),
    ),
    home: wrapped,
  );
}

void main() {
  testWidgets(
    'DailyStepsPage uses Style C only below goal and shares Style A pulse when goal is reached',
    (tester) async {
      final today = _today();
      final pendingRepo = FakeDailyStepsRepository()
        ..records[formatStepsDate(today)] = _stepRecord(today, 6500)
        ..goal = StepGoal(
          userId: fakeStepsOwner,
          dailyTarget: 10000,
          createdAt: DateTime.utc(2026, 12, 1),
          updatedAt: DateTime.utc(2026, 12, 1),
        );

      await tester.pumpWidget(
        _wrapApp(DailyStepsPage(repository: pendingRepo)),
      );
      await _pumpSettleSafe(tester);

      expect(find.byType(AmbientMotionHost), findsOneWidget);
      expect(find.byKey(_summaryHostKey), findsOneWidget);
      final pendingBackdrop = tester.widget<FitTrackAmbientBackdrop>(
        find.byKey(_summaryBackdropKey),
      );
      expect(pendingBackdrop.primaryStyle, FitTrackAmbientStyle.flowingLines);
      expect(pendingBackdrop.secondaryStyle, isNull);
      expect(find.byType(FitTrackEnergyPulse), findsNothing);
      expect(find.text('6,500'), findsOneWidget);

      // Step count and progress bar stay static outside the backdrop.
      expect(
        find.descendant(
          of: find.byKey(_summaryBackdropKey),
          matching: find.byKey(const Key('daily_steps_count')),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byKey(_summaryBackdropKey),
          matching: find.byKey(const Key('daily_steps_progress_indicator')),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byKey(_summaryBackdropKey),
          matching: find.byType(IgnorePointer),
        ),
        findsWidgets,
      );
      expect(
        find.descendant(
          of: find.byKey(_summaryBackdropKey),
          matching: find.byType(ExcludeSemantics),
        ),
        findsWidgets,
      );

      final achievedRepo = FakeDailyStepsRepository()
        ..records[formatStepsDate(today)] = _stepRecord(today, 10500)
        ..goal = StepGoal(
          userId: fakeStepsOwner,
          dailyTarget: 10000,
          createdAt: DateTime.utc(2026, 12, 1),
          updatedAt: DateTime.utc(2026, 12, 1),
        );
      await tester.pumpWidget(
        _wrapApp(
          DailyStepsPage(
            key: const ValueKey('achieved_steps'),
            repository: achievedRepo,
          ),
        ),
      );
      await _pumpSettleSafe(tester);

      final achievedBackdrop = tester.widget<FitTrackAmbientBackdrop>(
        find.byKey(_summaryBackdropKey),
      );
      expect(achievedBackdrop.primaryStyle, FitTrackAmbientStyle.flowingLines);
      expect(achievedBackdrop.secondaryStyle, FitTrackAmbientStyle.energyPulse);
      final controller = _controllerOf(tester, _summaryBackdropKey);
      final lines = tester.widget<FitTrackFlowingLines>(
        find.byType(FitTrackFlowingLines),
      );
      final pulse = tester.widget<FitTrackEnergyPulse>(
        find.byType(FitTrackEnergyPulse),
      );
      expect(identical(lines.progress, controller.progress), isTrue);
      expect(identical(pulse.progress, controller.progress), isTrue);
      expect(
        find.byKey(const Key('daily_steps_goal_complete')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'DailyStepsHistoryPage uses Style E + Style C on Date range header while preserving range filters and static records',
    (tester) async {
      final today = _today();
      final repo = FakeDailyStepsRepository()
        ..records[formatStepsDate(today)] = _stepRecord(today, 8200, id: 1)
        ..records[formatStepsDate(today.subtract(const Duration(days: 1)))] =
            _stepRecord(today.subtract(const Duration(days: 1)), 9100, id: 2);

      await tester.pumpWidget(
        _wrapApp(DailyStepsHistoryPage(repository: repo)),
      );
      await _pumpSettleSafe(tester);

      expect(find.byType(AmbientMotionHost), findsOneWidget);
      expect(find.byKey(_historyHostKey), findsOneWidget);
      final backdrop = tester.widget<FitTrackAmbientBackdrop>(
        find.byKey(_historyBackdropKey),
      );
      expect(backdrop.primaryStyle, FitTrackAmbientStyle.animatedGradient);
      expect(backdrop.secondaryStyle, FitTrackAmbientStyle.flowingLines);

      final controller = _controllerOf(tester, _historyBackdropKey);
      final gradient = tester.widget<FitTrackAnimatedGradient>(
        find.byType(FitTrackAnimatedGradient),
      );
      final lines = tester.widget<FitTrackFlowingLines>(
        find.byType(FitTrackFlowingLines),
      );
      expect(identical(gradient.progress, controller.progress), isTrue);
      expect(identical(lines.progress, controller.progress), isTrue);

      // Record rows remain outside the motion backdrop.
      expect(
        find.descendant(
          of: find.byKey(_historyBackdropKey),
          matching: find.byKey(
            const Key(
              'step_history_count_123e4567-e89b-42d3-a456-400000000001',
            ),
          ),
        ),
        findsNothing,
      );

      final sevenDays = find.text('7 days');
      await tester.ensureVisible(sevenDays);
      await tester.tap(sevenDays);
      await _pumpSettleSafe(tester);
      expect(find.text('8,200 steps'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'reduced motion, visible gate, app lifecycle, opaque route, and disposal work on DailyStepsPage',
    (tester) async {
      final today = _today();
      final repo = FakeDailyStepsRepository()
        ..records[formatStepsDate(today)] = _stepRecord(today, 10200)
        ..goal = StepGoal(
          userId: fakeStepsOwner,
          dailyTarget: 10000,
          createdAt: DateTime.utc(2026, 12, 1),
          updatedAt: DateTime.utc(2026, 12, 1),
        );

      await tester.pumpWidget(
        _wrapApp(
          DailyStepsPage(repository: repo),
          motionConfig: const FitTrackMotionConfig(reducedMotion: true),
        ),
      );
      await _pumpSettleSafe(tester);
      final reducedController = _controllerOf(tester, _summaryBackdropKey);
      expect(reducedController.isAnimating, isFalse);
      expect(
        reducedController.value,
        FitTrackMotion.reducedMotionStaticProgress,
      );

      await tester.pumpWidget(
        _wrapApp(
          DailyStepsPage(
            key: const ValueKey('live_steps'),
            repository: repo,
            visible: true,
          ),
        ),
      );
      await _pumpSettleSafe(tester);
      final controller = _controllerOf(tester, _summaryBackdropKey);
      expect(controller.isAnimating, isTrue);

      await tester.pumpWidget(
        _wrapApp(
          DailyStepsPage(
            key: const ValueKey('live_steps'),
            repository: repo,
            visible: false,
          ),
        ),
      );
      await _pumpSettleSafe(tester);
      expect(
        identical(_controllerOf(tester, _summaryBackdropKey), controller),
        isTrue,
      );
      expect(controller.isAnimating, isFalse);

      await tester.pumpWidget(
        _wrapApp(
          DailyStepsPage(
            key: const ValueKey('live_steps'),
            repository: repo,
            visible: true,
          ),
        ),
      );
      await _pumpSettleSafe(tester);
      expect(controller.isAnimating, isTrue);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await _pumpSettleSafe(tester);
      expect(controller.isAnimating, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _pumpSettleSafe(tester);
      expect(controller.isAnimating, isTrue);

      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('Overlay')),
        ),
      );
      await _pumpSettleSafe(tester);
      expect(controller.isAnimating, isFalse);
      navigator.pop();
      await _pumpSettleSafe(tester);
      expect(controller.isAnimating, isTrue);

      await tester.pumpWidget(_wrapApp(const SizedBox.shrink()));
      await _pumpSettleSafe(tester);
      expect(controller.isDisposed, isTrue);
    },
  );

  testWidgets(
    'Daily Steps screens render cleanly across light/dark themes and compact, Galaxy A55, and Chrome viewports',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final today = _today();
      final repo = FakeDailyStepsRepository()
        ..records[formatStepsDate(today)] = _stepRecord(today, 9000)
        ..goal = StepGoal(
          userId: fakeStepsOwner,
          dailyTarget: 10000,
          createdAt: DateTime.utc(2026, 12, 1),
          updatedAt: DateTime.utc(2026, 12, 1),
        );
      const viewports = [
        (size: Size(320, 640), scale: 2.0),
        (size: Size(412, 915), scale: 1.0),
        (size: Size(720, 1600), scale: 1.0),
      ];
      for (final mode in const [ThemeMode.light, ThemeMode.dark]) {
        for (final vp in viewports) {
          tester.view.devicePixelRatio = 1.0;
          tester.view.physicalSize = vp.size;
          await tester.pumpWidget(
            _wrapApp(
              DailyStepsPage(repository: repo),
              themeMode: mode,
              textScale: vp.scale,
            ),
          );
          await _pumpSettleSafe(tester);
          expect(tester.takeException(), isNull);
          expect(find.byType(AmbientMotionHost), findsOneWidget);
        }
      }
    },
  );

  testWidgets(
    'DailyStepsPage animates progress bar, count, and remaining steps on updates and clamps over-goal progress',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        final today = _today();
        final repo = FakeDailyStepsRepository()
          ..records[formatStepsDate(today)] = _stepRecord(today, 2500)
          ..goal = StepGoal(
            userId: fakeStepsOwner,
            dailyTarget: 10000,
            createdAt: DateTime.utc(2026, 12, 1),
            updatedAt: DateTime.utc(2026, 12, 1),
          );

        await tester.pumpWidget(_wrapApp(DailyStepsPage(repository: repo)));
        await _pumpSettleSafe(tester);
        expect(
          tester
              .widget<LinearProgressIndicator>(
                find.byKey(const Key('daily_steps_progress_indicator')),
              )
              .value,
          closeTo(0.25, 1e-6),
        );
        expect(
          tester.widget<Text>(find.byKey(const Key('daily_steps_count'))).data,
          '2,500',
        );

        // Update steps from 2,500 -> 7,500 (0.25 -> 0.75) and check mid-flight interpolation.
        repo.records[formatStepsDate(today)] = _stepRecord(today, 7500);
        await tester.tap(find.byKey(const Key('refresh_daily_steps')));
        await tester.pump();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 110));
        final midProgress = tester
            .widget<LinearProgressIndicator>(
              find.byKey(const Key('daily_steps_progress_indicator')),
            )
            .value!;
        expect(midProgress, greaterThan(0.25));
        expect(midProgress, lessThan(0.75));
        expect(find.bySemanticsLabel('7,500'), findsOneWidget);

        await _pumpSettleSafe(tester);
        expect(
          tester
              .widget<LinearProgressIndicator>(
                find.byKey(const Key('daily_steps_progress_indicator')),
              )
              .value,
          closeTo(0.75, 1e-6),
        );
        expect(
          tester.widget<Text>(find.byKey(const Key('daily_steps_count'))).data,
          '7,500',
        );

        // Over-goal clamps progress bar at 1.0 while displaying accurate count.
        repo.records[formatStepsDate(today)] = _stepRecord(today, 12500);
        await tester.tap(find.byKey(const Key('refresh_daily_steps')));
        await _pumpSettleSafe(tester);
        expect(
          tester
              .widget<LinearProgressIndicator>(
                find.byKey(const Key('daily_steps_progress_indicator')),
              )
              .value,
          1.0,
        );
        expect(
          tester.widget<Text>(find.byKey(const Key('daily_steps_count'))).data,
          '12,500',
        );
        expect(
          find.byKey(const Key('daily_steps_goal_complete')),
          findsOneWidget,
        );
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'DailyStepsPage keeps unrecorded state distinct from zero and snaps under reduced motion and disabled TickerMode',
    (tester) async {
      final today = _today();
      final repo = FakeDailyStepsRepository()
        ..goal = StepGoal(
          userId: fakeStepsOwner,
          dailyTarget: 10000,
          createdAt: DateTime.utc(2026, 12, 1),
          updatedAt: DateTime.utc(2026, 12, 1),
        );

      await tester.pumpWidget(
        _wrapApp(
          DailyStepsPage(repository: repo),
          motionConfig: const FitTrackMotionConfig(reducedMotion: true),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(
        tester.widget<Text>(find.byKey(const Key('daily_steps_count'))).data,
        'Not recorded',
      );
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byKey(const Key('daily_steps_progress_indicator')),
            )
            .value,
        0.0,
      );

      // Recording steps under reduced motion snaps immediately.
      repo.records[formatStepsDate(today)] = _stepRecord(today, 6000);
      await tester.tap(find.byKey(const Key('refresh_daily_steps')));
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(
        tester.widget<Text>(find.byKey(const Key('daily_steps_count'))).data,
        '6,000',
      );
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byKey(const Key('daily_steps_progress_indicator')),
            )
            .value,
        closeTo(0.6, 1e-6),
      );

      // Disabled TickerMode inside MaterialApp also snaps immediately.
      await tester.pumpWidget(
        _wrapApp(
          TickerMode(
            enabled: false,
            child: DailyStepsPage(
              key: const ValueKey('tm_steps'),
              repository: repo,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.pump();
      repo.records[formatStepsDate(today)] = _stepRecord(today, 8500);
      await tester.tap(find.byKey(const Key('refresh_daily_steps')));
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(
        tester.widget<Text>(find.byKey(const Key('daily_steps_count'))).data,
        '8,500',
      );
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byKey(const Key('daily_steps_progress_indicator')),
            )
            .value,
        closeTo(0.85, 1e-6),
      );
    },
  );
}
