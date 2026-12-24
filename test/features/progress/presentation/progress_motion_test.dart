import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fittrack/core/constants/app_spacing.dart';
import 'package:fittrack/core/motion/ambient_ticker_controller.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/home/domain/home_dashboard.dart';
import 'package:fittrack/features/progress/domain/goal_completion_analytics.dart';
import 'package:fittrack/features/progress/domain/progress_analytics_range.dart';
import 'package:fittrack/features/progress/domain/weekly_progress_analytics.dart';
import 'package:fittrack/features/progress/presentation/progress_goal_completion_section.dart';
import 'package:fittrack/features/progress/presentation/progress_page.dart';
import 'package:fittrack/features/progress/presentation/weekly_progress_section.dart';
import 'package:fittrack/features/weight/domain/weight_goal.dart';
import 'package:fittrack/features/weight/domain/weight_record.dart';
import 'package:fittrack/shared/widgets/app_card.dart';
import 'package:fittrack/core/motion/fit_track_ambient_backdrop.dart';
import 'package:fittrack/core/motion/fit_track_animated_gradient.dart';
import 'package:fittrack/core/motion/fit_track_energy_pulse.dart';
import 'package:fittrack/core/motion/fit_track_flowing_lines.dart';

const _owner = '123e4567-e89b-42d3-a456-426614174000';
final _audit = DateTime.utc(2026, 1, 1);

const _progressHeaderHostKey = Key('progress_header_motion_host');
const _progressHeaderBackdropKey = Key('progress_header_motion_backdrop');
const _weeklyHeaderHostKey = Key('weekly_progress_header_motion_host');
const _weeklyHeaderBackdropKey = Key('weekly_progress_header_motion_backdrop');
const _longTermHeaderHostKey = Key('long_term_header_motion_host');
const _longTermHeaderBackdropKey = Key('long_term_header_motion_backdrop');
const _goalCompletionHostKey = Key('goal_completion_motion_host');
const _goalCompletionBackdropKey = Key('goal_completion_motion_backdrop');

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

Widget _wrapApp(
  Widget child, {
  ThemeMode themeMode = ThemeMode.light,
  FitTrackMotionConfig? motionConfig,
  double textScale = 1.0,
}) {
  Widget home = Scaffold(body: child);
  if (motionConfig != null) {
    home = FitTrackMotionScope(config: motionConfig, child: home);
  }
  return MaterialApp(
    theme: AppTheme.light,
    darkTheme: AppTheme.dark,
    themeMode: themeMode,
    builder: (context, inner) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: inner ?? const SizedBox.shrink(),
    ),
    home: home,
  );
}

DailyGoalSourceSnapshot _emptyGoalSource(String title) =>
    DailyGoalSourceSnapshot(
      title: title,
      manageLabel: 'Manage goals',
      loading: false,
      unavailable: false,
      targetUnavailable: false,
      partial: false,
      targets: const {},
      days: const {},
      onRetry: () {},
      onManage: () {},
    );

WeightGoalSourceSnapshot _weightGoalSnapshot({required bool achieved}) {
  final today = DateTime.now();
  final date = DateTime.utc(today.year, today.month, today.day);
  final goal = WeightGoal(
    id: '123e4567-e89b-42d3-a456-426614174001',
    ownerUserId: _owner,
    targetWeightKg: 70,
    goalCreatedOn: date.subtract(const Duration(days: 7)),
    createdAt: _audit,
    updatedAt: _audit,
  );
  final records = [
    WeightRecord(
      id: '123e4567-e89b-42d3-a456-000000000001',
      ownerUserId: _owner,
      weightKg: 80,
      measuredOn: date.subtract(const Duration(days: 7)),
      createdAt: _audit,
      updatedAt: _audit,
    ),
    WeightRecord(
      id: '123e4567-e89b-42d3-a456-000000000002',
      ownerUserId: _owner,
      weightKg: achieved ? 69 : 75,
      measuredOn: date,
      createdAt: _audit,
      updatedAt: _audit,
    ),
  ];
  final tracking = WeightGoalTrackingAnalytics.calculate(
    goal: goal,
    records: records,
    now: date,
  );
  return WeightGoalSourceSnapshot(
    loading: false,
    historyUnavailable: false,
    goalUnavailable: false,
    goalConfigured: true,
    latestRecordedKg: tracking.latestRecordedKg,
    goalCreatedOn: goal.goalCreatedOn,
    analytics: tracking,
    onRetry: () {},
    onManage: () {},
  );
}

WeeklyProgressAnalytics _sampleWeeklyAnalytics() {
  final start = DateTime.utc(2025, 1, 6);
  final previousStart = start.subtract(const Duration(days: 7));
  final current = HomeDashboardWeeklySummary(
    from: start,
    through: start.add(const Duration(days: 6)),
    days: List.generate(
      7,
      (i) => HomeDashboardWeeklyDay(
        date: start.add(Duration(days: i)),
        steps: 8000,
        completedStrengthWorkouts: i == 0 ? 1 : 0,
      ),
    ),
  );
  final previous = HomeDashboardWeeklySummary(
    from: previousStart,
    through: previousStart.add(const Duration(days: 6)),
    days: List.generate(
      7,
      (i) => HomeDashboardWeeklyDay(
        date: previousStart.add(Duration(days: i)),
        steps: 7000,
        completedStrengthWorkouts: 0,
      ),
    ),
  );
  return WeeklyProgressAnalytics(
    current: current,
    previous: previous,
    comparisonDayCount: 7,
  );
}

void main() {
  testWidgets(
    'ProgressPage mounts four shared-controller hosts with Style E and Style C headers and preserves semantics',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        await tester.pumpWidget(_wrapApp(const ProgressPage()));
        await _pumpSettleSafe(tester);

        // Four Prompt 8 hosts plus ProgressActivityHistorySection header host (Prompt 9).
        expect(find.byType(AmbientMotionHost), findsNWidgets(5));
        expect(find.byKey(_progressHeaderHostKey), findsOneWidget);
        expect(find.byKey(_weeklyHeaderHostKey), findsOneWidget);
        expect(find.byKey(_longTermHeaderHostKey), findsOneWidget);
        expect(find.byKey(_goalCompletionHostKey), findsOneWidget);

        // Progress overview header: Style E + Style C sharing one controller.
        final progressBackdrop = tester.widget<FitTrackAmbientBackdrop>(
          find.byKey(_progressHeaderBackdropKey),
        );
        expect(
          progressBackdrop.primaryStyle,
          FitTrackAmbientStyle.animatedGradient,
        );
        expect(
          progressBackdrop.secondaryStyle,
          FitTrackAmbientStyle.flowingLines,
        );
        final progressController = _controllerOf(
          tester,
          _progressHeaderBackdropKey,
        );
        final progressGradient = tester.widget<FitTrackAnimatedGradient>(
          find.descendant(
            of: find.byKey(_progressHeaderBackdropKey),
            matching: find.byType(FitTrackAnimatedGradient),
          ),
        );
        final progressLines = tester.widget<FitTrackFlowingLines>(
          find.descendant(
            of: find.byKey(_progressHeaderBackdropKey),
            matching: find.byType(FitTrackFlowingLines),
          ),
        );
        expect(
          identical(progressGradient.progress, progressController.progress),
          isTrue,
        );
        expect(
          identical(progressLines.progress, progressController.progress),
          isTrue,
        );

        // Long-term progress header: Style E + Style C sharing one controller.
        final longTermBackdrop = tester.widget<FitTrackAmbientBackdrop>(
          find.byKey(_longTermHeaderBackdropKey),
        );
        expect(
          longTermBackdrop.primaryStyle,
          FitTrackAmbientStyle.animatedGradient,
        );
        expect(
          longTermBackdrop.secondaryStyle,
          FitTrackAmbientStyle.flowingLines,
        );
        final longTermController = _controllerOf(
          tester,
          _longTermHeaderBackdropKey,
        );
        final longTermGradient = tester.widget<FitTrackAnimatedGradient>(
          find.descendant(
            of: find.byKey(_longTermHeaderBackdropKey),
            matching: find.byType(FitTrackAnimatedGradient),
          ),
        );
        final longTermLines = tester.widget<FitTrackFlowingLines>(
          find.descendant(
            of: find.byKey(_longTermHeaderBackdropKey),
            matching: find.byType(FitTrackFlowingLines),
          ),
        );
        expect(
          identical(longTermGradient.progress, longTermController.progress),
          isTrue,
        );
        expect(
          identical(longTermLines.progress, longTermController.progress),
          isTrue,
        );

        // Existing heading semantics and icon well geometry stay intact.
        expect(find.byKey(const Key('progress_page_heading')), findsOneWidget);
        expect(
          tester
              .getSemantics(find.bySemanticsLabel('Progress'))
              .flagsCollection
              .isHeader,
          isTrue,
        );
        final iconWell = find.descendant(
          of: find.byKey(const Key('long_term_progress_heading')),
          matching: find.byType(Container),
        );
        expect(iconWell, findsOneWidget);
        expect(
          tester.getSize(iconWell),
          const Size(AppSpacing.xl, AppSpacing.xl),
        );

        // Decorative layers remain pointer- and semantics-transparent.
        for (final key in const [
          _progressHeaderBackdropKey,
          _weeklyHeaderBackdropKey,
          _longTermHeaderBackdropKey,
          _goalCompletionBackdropKey,
        ]) {
          expect(
            find.descendant(
              of: find.byKey(key),
              matching: find.byType(IgnorePointer),
            ),
            findsWidgets,
          );
          expect(
            find.descendant(
              of: find.byKey(key),
              matching: find.byType(ExcludeSemantics),
            ),
            findsWidgets,
          );
        }

        // Static chart and summary containers never host ambient controllers.
        for (final staticKey in const [
          Key('goal_completion_daily_group'),
          Key('goal_completion_weight_group'),
          Key('weekly_comparison_context'),
        ]) {
          if (tester.any(find.byKey(staticKey))) {
            expect(
              find.descendant(
                of: find.byKey(staticKey),
                matching: find.byType(AmbientMotionHost),
              ),
              findsNothing,
            );
          }
        }
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'WeeklyProgressSection uses Style E only on its header, keeps metrics static, and preserves week navigation',
    (tester) async {
      var previousTaps = 0;
      await tester.pumpWidget(
        _wrapApp(
          SingleChildScrollView(
            child: WeeklyProgressSection(
              analytics: _sampleWeeklyAnalytics(),
              selectedDate: DateTime(2025, 1, 8),
              currentWeekStart: DateTime(2025, 1, 6),
              loading: false,
              error: null,
              onPrevious: () => previousTaps += 1,
              onNext: () {},
              onRetry: () {},
            ),
          ),
        ),
      );
      await _pumpSettleSafe(tester);

      expect(find.byType(AmbientMotionHost), findsOneWidget);
      final backdrop = tester.widget<FitTrackAmbientBackdrop>(
        find.byKey(_weeklyHeaderBackdropKey),
      );
      expect(backdrop.primaryStyle, FitTrackAmbientStyle.animatedGradient);
      expect(backdrop.secondaryStyle, isNull);
      expect(find.byType(FitTrackEnergyPulse), findsNothing);
      expect(find.byType(FitTrackFlowingLines), findsNothing);

      // Comparison context and metric body stay outside the motion backdrop.
      expect(
        find.descendant(
          of: find.byKey(_weeklyHeaderBackdropKey),
          matching: find.byKey(const Key('weekly_comparison_context')),
        ),
        findsNothing,
      );
      expect(
        find.byKey(const Key('weekly_comparison_context')),
        findsOneWidget,
      );

      // Week navigation remains interactive through the backdrop stack.
      await tester.tap(find.byTooltip('Previous week'));
      await _pumpSettleSafe(tester);
      expect(previousTaps, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'ProgressGoalCompletionSection adds shared-controller Style A pulse only when weight goal is achieved',
    (tester) async {
      Widget buildSection({required bool achieved}) => _wrapApp(
        SingleChildScrollView(
          child: ProgressGoalCompletionSection(
            range: ProgressAnalyticsRange.thirtyDays,
            nutrition: _emptyGoalSource('Nutrition goals'),
            hydration: _emptyGoalSource('Hydration goal'),
            steps: _emptyGoalSource('Daily steps goal'),
            weight: _weightGoalSnapshot(achieved: achieved),
          ),
        ),
      );

      // Not achieved: Style E only, no pulse.
      await tester.pumpWidget(buildSection(achieved: false));
      await _pumpSettleSafe(tester);

      expect(find.byType(AppCard), findsOneWidget);
      expect(find.byType(AmbientMotionHost), findsOneWidget);
      final pendingBackdrop = tester.widget<FitTrackAmbientBackdrop>(
        find.byKey(_goalCompletionBackdropKey),
      );
      expect(
        pendingBackdrop.primaryStyle,
        FitTrackAmbientStyle.animatedGradient,
      );
      expect(pendingBackdrop.secondaryStyle, isNull);
      expect(find.byType(FitTrackEnergyPulse), findsNothing);

      // Achieved: Style E + Style A sharing the same single controller.
      await tester.pumpWidget(buildSection(achieved: true));
      await _pumpSettleSafe(tester);

      expect(find.byType(AppCard), findsOneWidget);
      expect(find.byType(AmbientMotionHost), findsOneWidget);
      final achievedBackdrop = tester.widget<FitTrackAmbientBackdrop>(
        find.byKey(_goalCompletionBackdropKey),
      );
      expect(
        achievedBackdrop.primaryStyle,
        FitTrackAmbientStyle.animatedGradient,
      );
      expect(achievedBackdrop.secondaryStyle, FitTrackAmbientStyle.energyPulse);
      expect(find.byType(FitTrackEnergyPulse), findsOneWidget);

      final controller = _controllerOf(tester, _goalCompletionBackdropKey);
      final gradient = tester.widget<FitTrackAnimatedGradient>(
        find.byType(FitTrackAnimatedGradient),
      );
      final pulse = tester.widget<FitTrackEnergyPulse>(
        find.byType(FitTrackEnergyPulse),
      );
      expect(identical(gradient.progress, controller.progress), isTrue);
      expect(identical(pulse.progress, controller.progress), isTrue);

      // Daily and weight goal detail groups remain static outside the backdrop.
      expect(
        find.descendant(
          of: find.byKey(_goalCompletionBackdropKey),
          matching: find.byKey(const Key('goal_completion_daily_group')),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byKey(_goalCompletionBackdropKey),
          matching: find.byKey(const Key('goal_completion_weight_group')),
        ),
        findsNothing,
      );
      expect(
        find.byKey(const Key('goal_completion_daily_group')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('goal_completion_weight_group')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'reduced motion freezes Progress and achieved-goal controllers at static progress while preserving readouts',
    (tester) async {
      await tester.pumpWidget(
        _wrapApp(
          const ProgressPage(),
          motionConfig: const FitTrackMotionConfig(reducedMotion: true),
        ),
      );
      await _pumpSettleSafe(tester);

      for (final key in const [
        _progressHeaderBackdropKey,
        _weeklyHeaderBackdropKey,
        _longTermHeaderBackdropKey,
        _goalCompletionBackdropKey,
      ]) {
        final controller = _controllerOf(tester, key);
        expect(controller.isAnimating, isFalse);
        expect(controller.value, FitTrackMotion.reducedMotionStaticProgress);
      }
      expect(find.text('Progress'), findsWidgets);
      expect(find.text('Weekly progress'), findsWidgets);
      expect(find.text('Long-term progress'), findsOneWidget);
      expect(find.text('Goal completion'), findsOneWidget);

      await tester.pumpWidget(
        _wrapApp(
          SingleChildScrollView(
            child: ProgressGoalCompletionSection(
              range: ProgressAnalyticsRange.thirtyDays,
              nutrition: _emptyGoalSource('Nutrition goals'),
              hydration: _emptyGoalSource('Hydration goal'),
              steps: _emptyGoalSource('Daily steps goal'),
              weight: _weightGoalSnapshot(achieved: true),
            ),
          ),
          motionConfig: const FitTrackMotionConfig(reducedMotion: true),
        ),
      );
      await _pumpSettleSafe(tester);

      final achievedController = _controllerOf(
        tester,
        _goalCompletionBackdropKey,
      );
      expect(achievedController.isAnimating, isFalse);
      expect(
        achievedController.value,
        FitTrackMotion.reducedMotionStaticProgress,
      );
      expect(
        find.byKey(const Key('goal_completion_weight_indicator')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'visibility gate, app lifecycle, and opaque routes pause and resume controllers while preserving identity',
    (tester) async {
      await tester.pumpWidget(_wrapApp(const ProgressPage(visible: true)));
      await _pumpSettleSafe(tester);

      final keys = const [
        _progressHeaderBackdropKey,
        _weeklyHeaderBackdropKey,
        _longTermHeaderBackdropKey,
        _goalCompletionBackdropKey,
      ];
      final initialControllers = [
        for (final key in keys) _controllerOf(tester, key),
      ];
      for (final controller in initialControllers) {
        expect(controller.isAnimating, isTrue);
      }

      // Visibility gate pause preserves controller identity.
      await tester.pumpWidget(_wrapApp(const ProgressPage(visible: false)));
      await _pumpSettleSafe(tester);
      for (var i = 0; i < keys.length; i += 1) {
        final controller = _controllerOf(tester, keys[i]);
        expect(identical(controller, initialControllers[i]), isTrue);
        expect(controller.isAnimating, isFalse);
      }

      // Visibility gate resume restarts the same controllers.
      await tester.pumpWidget(_wrapApp(const ProgressPage(visible: true)));
      await _pumpSettleSafe(tester);
      for (var i = 0; i < keys.length; i += 1) {
        final controller = _controllerOf(tester, keys[i]);
        expect(identical(controller, initialControllers[i]), isTrue);
        expect(controller.isAnimating, isTrue);
      }

      // App lifecycle paused / resumed.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await _pumpSettleSafe(tester);
      for (final controller in initialControllers) {
        expect(controller.isAnimating, isFalse);
      }
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _pumpSettleSafe(tester);
      for (final controller in initialControllers) {
        expect(controller.isAnimating, isTrue);
      }

      // Opaque route pauses controllers via TickerMode; pop resumes them.
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('Overlay route')),
        ),
      );
      await _pumpSettleSafe(tester);
      expect(find.text('Overlay route'), findsOneWidget);
      for (final controller in initialControllers) {
        expect(controller.isAnimating, isFalse);
      }
      navigator.pop();
      await _pumpSettleSafe(tester);
      for (final controller in initialControllers) {
        expect(controller.isAnimating, isTrue);
      }
    },
  );

  testWidgets(
    'range selector stays interactive and all hosts dispose cleanly on unmount',
    (tester) async {
      await tester.pumpWidget(_wrapApp(const ProgressPage()));
      await _pumpSettleSafe(tester);

      final controllers = [
        for (final key in const [
          _progressHeaderBackdropKey,
          _weeklyHeaderBackdropKey,
          _longTermHeaderBackdropKey,
          _goalCompletionBackdropKey,
        ])
          _controllerOf(tester, key),
      ];

      final ninetyDays = find.text('90 days');
      await tester.ensureVisible(ninetyDays);
      await tester.tap(ninetyDays);
      await _pumpSettleSafe(tester);
      expect(
        find.text('Completed workout records · 90 days selected'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(_wrapApp(const SizedBox.shrink()));
      await _pumpSettleSafe(tester);
      for (final controller in controllers) {
        expect(controller.isDisposed, isTrue);
      }
    },
  );

  testWidgets(
    'light and dark themes render cleanly across compact, Galaxy A55, and Chrome viewports',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const viewports = [
        (name: 'compact 320x640 @ 2.0x', size: Size(320, 640), scale: 2.0),
        (name: 'Galaxy A55 412x915', size: Size(412, 915), scale: 1.0),
        (name: 'Chrome 720x1600', size: Size(720, 1600), scale: 1.0),
      ];

      for (final themeMode in const [ThemeMode.light, ThemeMode.dark]) {
        for (final vp in viewports) {
          tester.view.devicePixelRatio = 1.0;
          tester.view.physicalSize = vp.size;
          await tester.pumpWidget(
            _wrapApp(
              const ProgressPage(),
              themeMode: themeMode,
              textScale: vp.scale,
            ),
          );
          await _pumpSettleSafe(tester);

          expect(
            tester.takeException(),
            isNull,
            reason: 'Unexpected exception for $themeMode / ${vp.name}',
          );
          // Four Prompt 8 hosts plus ProgressActivityHistorySection header host (Prompt 9).
          expect(find.byType(AmbientMotionHost), findsNWidgets(5));
        }
      }
    },
  );
}
