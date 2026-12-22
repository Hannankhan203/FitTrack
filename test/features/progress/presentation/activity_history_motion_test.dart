import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fittrack/core/motion/ambient_ticker_controller.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/features/progress/data/progress_activity_history_repository.dart';
import 'package:fittrack/features/progress/domain/activity_history.dart';
import 'package:fittrack/features/progress/domain/progress_analytics_range.dart';
import 'package:fittrack/features/progress/presentation/progress_activity_history_section.dart';
import 'package:fittrack/shared/widgets/motion/fit_track_ambient_backdrop.dart';
import 'package:fittrack/shared/widgets/motion/fit_track_animated_gradient.dart';
import 'package:fittrack/shared/widgets/motion/fit_track_flowing_lines.dart';

const _owner = '123e4567-e89b-42d3-a456-426614174000';
const _hostKey = Key('activity_history_header_motion_host');
const _backdropKey = Key('activity_history_header_motion_backdrop');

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

class _FakeActivityHistoryRepo implements ProgressActivityHistoryRepository {
  _FakeActivityHistoryRepo(this.result);
  final ActivityHistoryResult result;
  @override
  String? currentUserId = _owner;

  @override
  Future<ActivityHistoryResult> load(ProgressAnalyticsRange range) async =>
      result;
}

ActivityHistoryResult _sampleResult() {
  final day = DateTime.utc(2026, 12, 9);
  return ActivityHistoryResult(
    activities: [
      ProgressActivity(
        category: ProgressActivityCategory.steps,
        recordId: 'step-id',
        calendarDate: day,
        title: 'Daily steps',
        description: '8,000 steps · manual',
      ),
      ProgressActivity(
        category: ProgressActivityCategory.nutrition,
        recordId: 'meal-id',
        calendarDate: day,
        title: 'Roti / Chapati',
        description: 'Lunch · 300 kcal · 100 g',
      ),
      ProgressActivity(
        category: ProgressActivityCategory.cardio,
        recordId: 'cardio-id',
        calendarDate: day,
        occurredAt: DateTime.utc(2026, 12, 9, 14),
        title: 'Evening walk',
        description: '30 min · 2 km',
      ),
    ],
    sources: const {
      ProgressActivityCategory.steps: ActivitySourceState.loaded,
      ProgressActivityCategory.nutrition: ActivitySourceState.loaded,
      ProgressActivityCategory.cardio: ActivitySourceState.loaded,
    },
  );
}

Widget _wrapApp(
  Widget section, {
  ThemeMode themeMode = ThemeMode.light,
  FitTrackMotionConfig? motionConfig,
  double textScale = 1.0,
}) {
  Widget body = SingleChildScrollView(child: section);
  if (motionConfig != null) {
    body = FitTrackMotionScope(config: motionConfig, child: body);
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
    home: Scaffold(body: body),
  );
}

void main() {
  testWidgets(
    'ProgressActivityHistorySection uses shared Style E + Style C header, keeps records and filters static and interactive',
    (tester) async {
      final repo = _FakeActivityHistoryRepo(_sampleResult());
      ProgressActivity? opened;

      await tester.pumpWidget(
        _wrapApp(
          ProgressActivityHistorySection(
            repository: repo,
            range: ProgressAnalyticsRange.thirtyDays,
            onOpenActivity: (activity) => opened = activity,
          ),
        ),
      );
      await _pumpSettleSafe(tester);

      expect(find.byType(AmbientMotionHost), findsOneWidget);
      expect(find.byKey(_hostKey), findsOneWidget);
      final backdrop = tester.widget<FitTrackAmbientBackdrop>(
        find.byKey(_backdropKey),
      );
      expect(backdrop.primaryStyle, FitTrackAmbientStyle.animatedGradient);
      expect(backdrop.secondaryStyle, FitTrackAmbientStyle.flowingLines);

      final controller = _controllerOf(tester, _backdropKey);
      final gradient = tester.widget<FitTrackAnimatedGradient>(
        find.byType(FitTrackAnimatedGradient),
      );
      final lines = tester.widget<FitTrackFlowingLines>(
        find.byType(FitTrackFlowingLines),
      );
      expect(identical(gradient.progress, controller.progress), isTrue);
      expect(identical(lines.progress, controller.progress), isTrue);

      // Decorative layers remain pointer- and semantics-transparent.
      expect(
        find.descendant(
          of: find.byKey(_backdropKey),
          matching: find.byType(IgnorePointer),
        ),
        findsWidgets,
      );
      expect(
        find.descendant(
          of: find.byKey(_backdropKey),
          matching: find.byType(ExcludeSemantics),
        ),
        findsWidgets,
      );

      // Filter chips and activity rows remain outside the motion backdrop.
      expect(
        find.descendant(
          of: find.byKey(_backdropKey),
          matching: find.byKey(const Key('activity_filter_steps')),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byKey(_backdropKey),
          matching: find.byKey(const Key('progress_activity_steps:step-id')),
        ),
        findsNothing,
      );

      final stepsFilter = find.byKey(const Key('activity_filter_steps'));
      await tester.ensureVisible(stepsFilter);
      await tester.tap(stepsFilter);
      await _pumpSettleSafe(tester);
      expect(find.text('Daily steps'), findsOneWidget);
      expect(find.text('Roti / Chapati'), findsNothing);

      final stepRow = find.byKey(const Key('progress_activity_steps:step-id'));
      await tester.ensureVisible(stepRow);
      await tester.tap(stepRow);
      expect(opened?.category, ProgressActivityCategory.steps);
    },
  );

  testWidgets(
    'reduced motion, visible gate, app lifecycle, opaque route, and disposal work cleanly',
    (tester) async {
      final repo = _FakeActivityHistoryRepo(_sampleResult());

      await tester.pumpWidget(
        _wrapApp(
          ProgressActivityHistorySection(
            repository: repo,
            range: ProgressAnalyticsRange.thirtyDays,
            onOpenActivity: (_) {},
          ),
          motionConfig: const FitTrackMotionConfig(reducedMotion: true),
        ),
      );
      await _pumpSettleSafe(tester);
      final reducedController = _controllerOf(tester, _backdropKey);
      expect(reducedController.isAnimating, isFalse);
      expect(
        reducedController.value,
        FitTrackMotion.reducedMotionStaticProgress,
      );

      await tester.pumpWidget(
        _wrapApp(
          ProgressActivityHistorySection(
            key: const ValueKey('live_activity'),
            repository: repo,
            range: ProgressAnalyticsRange.thirtyDays,
            onOpenActivity: (_) {},
            visible: true,
          ),
        ),
      );
      await _pumpSettleSafe(tester);
      final controller = _controllerOf(tester, _backdropKey);
      expect(controller.isAnimating, isTrue);

      await tester.pumpWidget(
        _wrapApp(
          ProgressActivityHistorySection(
            key: const ValueKey('live_activity'),
            repository: repo,
            range: ProgressAnalyticsRange.thirtyDays,
            onOpenActivity: (_) {},
            visible: false,
          ),
        ),
      );
      await _pumpSettleSafe(tester);
      expect(identical(_controllerOf(tester, _backdropKey), controller), isTrue);
      expect(controller.isAnimating, isFalse);

      await tester.pumpWidget(
        _wrapApp(
          ProgressActivityHistorySection(
            key: const ValueKey('live_activity'),
            repository: repo,
            range: ProgressAnalyticsRange.thirtyDays,
            onOpenActivity: (_) {},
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
    'renders cleanly in light/dark themes across compact, Galaxy A55, and Chrome viewports',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repo = _FakeActivityHistoryRepo(_sampleResult());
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
              ProgressActivityHistorySection(
                repository: repo,
                range: ProgressAnalyticsRange.thirtyDays,
                onOpenActivity: (_) {},
              ),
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
}
