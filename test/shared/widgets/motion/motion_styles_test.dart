import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fittrack/core/motion/ambient_ticker_controller.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_colors.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/core/motion/fit_track_animated_gradient.dart';
import 'package:fittrack/core/motion/fit_track_energy_pulse.dart';
import 'package:fittrack/core/motion/fit_track_floating_particles.dart';
import 'package:fittrack/core/motion/fit_track_flowing_lines.dart';
import 'package:fittrack/core/motion/fit_track_heart_rate_rings.dart';

Widget _themedHarness({
  required ThemeData theme,
  required Widget child,
  bool disableAnimations = false,
  bool tickerModeEnabled = true,
  FitTrackMotionConfig? motionConfig,
}) {
  Widget content = Scaffold(body: Center(child: child));
  if (motionConfig != null) {
    content = FitTrackMotionScope(config: motionConfig, child: content);
  }
  return MaterialApp(
    theme: theme,
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: disableAnimations),
      child: TickerMode(enabled: tickerModeEnabled, child: content),
    ),
  );
}

void main() {
  group('FitTrack reusable animation styles', () {
    for (final theme in [AppTheme.light, AppTheme.dark]) {
      testWidgets(
        'renders all five styles cleanly under ${theme.brightness} theme with configurable parameters',
        (tester) async {
          const progress = AlwaysStoppedAnimation<double>(0.42);

          await tester.pumpWidget(
            _themedHarness(
              theme: theme,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  FitTrackEnergyPulse(
                    progress: progress,
                    waveCount: 4,
                    maxRadius: 48,
                    intensity: 0.9,
                    strokeWidth: 2.2,
                  ),
                  FitTrackFloatingParticles(
                    progress: progress,
                    particleCount: 12,
                    minRadius: 1.5,
                    maxRadius: 3.5,
                    intensity: 0.85,
                  ),
                  FitTrackFlowingLines(
                    progress: progress,
                    lineCount: 4,
                    strokeWidth: 1.5,
                    intensity: 0.75,
                    reverseDirection: true,
                  ),
                  FitTrackHeartRateRings(
                    progress: progress,
                    ringCount: 4,
                    showCenterAccent: false,
                    intensity: 0.95,
                  ),
                  FitTrackAnimatedGradient(
                    progress: progress,
                    colors: [AppColors.midnightNavy, AppColors.dataBlue],
                    opacity: 0.25,
                    intensity: 0.8,
                    borderRadius: BorderRadius.all(Radius.circular(16)),
                    child: SizedBox(
                      width: 140,
                      height: 40,
                      child: Center(child: Text('Gradient content')),
                    ),
                  ),
                ],
              ),
            ),
          );

          expect(find.byType(FitTrackEnergyPulse), findsOneWidget);
          expect(find.byType(FitTrackFloatingParticles), findsOneWidget);
          expect(find.byType(FitTrackFlowingLines), findsOneWidget);
          expect(find.byType(FitTrackHeartRateRings), findsOneWidget);
          expect(find.byType(FitTrackAnimatedGradient), findsOneWidget);
          expect(find.text('Gradient content'), findsOneWidget);
          // Supplied external progress avoids creating any internal hosts.
          expect(find.byType(AmbientMotionHost), findsNothing);
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets(
      'updates smoothly with shared AnimationController progress without creating duplicate controllers',
      (tester) async {
        final sharedController = AnimationController(
          vsync: const TestVSync(),
          duration: const Duration(milliseconds: 1000),
        );
        addTearDown(sharedController.dispose);

        await tester.pumpWidget(
          _themedHarness(
            theme: AppTheme.dark,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  FitTrackEnergyPulse(progress: sharedController),
                  FitTrackFloatingParticles(progress: sharedController),
                  FitTrackFlowingLines(progress: sharedController),
                  FitTrackHeartRateRings(progress: sharedController),
                  FitTrackAnimatedGradient(progress: sharedController),
                ],
              ),
            ),
          ),
        );

        expect(find.byType(AmbientMotionHost), findsNothing);
        sharedController.repeat();

        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(sharedController.value, closeTo(0.25, 0.05));

        await tester.pump(const Duration(milliseconds: 250));
        expect(sharedController.value, closeTo(0.50, 0.05));
        expect(tester.takeException(), isNull);

        sharedController.stop();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'stops ticking and holds static frame under reduced motion, hidden/disabled states, and TickerMode(false)',
      (tester) async {
        // Standalone mounting without external progress creates 1 host per style.
        await tester.pumpWidget(
          _themedHarness(
            theme: AppTheme.dark,
            child: const SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  FitTrackEnergyPulse(),
                  FitTrackFloatingParticles(),
                  FitTrackFlowingLines(),
                  FitTrackHeartRateRings(),
                  FitTrackAnimatedGradient(),
                ],
              ),
            ),
          ),
        );
        expect(find.byType(AmbientMotionHost), findsNWidgets(5));

        await tester.pumpWidget(
          _themedHarness(
            theme: AppTheme.dark,
            child: const FitTrackEnergyPulse(visible: true, enabled: true),
          ),
        );
        final pulsePaint = tester.element(
          find.descendant(
            of: find.byType(FitTrackEnergyPulse),
            matching: find.byType(CustomPaint),
          ),
        );
        final pulseController = AmbientMotionScope.maybeControllerOf(
          pulsePaint,
        );
        expect(pulseController, isNotNull);
        expect(pulseController!.isAnimating, isTrue);

        // Reduced motion stops ticker and snaps to staticProgress.
        await tester.pumpWidget(
          _themedHarness(
            theme: AppTheme.dark,
            disableAnimations: true,
            child: FitTrackEnergyPulse(visible: true, enabled: true),
          ),
        );
        expect(pulseController.isReducedMotion, isTrue);
        expect(pulseController.isAnimating, isFalse);
        expect(
          pulseController.value,
          FitTrackMotion.reducedMotionStaticProgress,
        );

        // Hidden state stops ticker cleanly.
        await tester.pumpWidget(
          _themedHarness(
            theme: AppTheme.dark,
            disableAnimations: false,
            child: FitTrackEnergyPulse(visible: false, enabled: true),
          ),
        );
        expect(pulseController.isAnimating, isFalse);

        // Disabled state stops ticker cleanly.
        await tester.pumpWidget(
          _themedHarness(
            theme: AppTheme.dark,
            disableAnimations: false,
            child: FitTrackEnergyPulse(visible: true, enabled: false),
          ),
        );
        expect(pulseController.isAnimating, isFalse);

        // TickerMode(enabled: false) stops ticker cleanly and disposes cleanly.
        await tester.pumpWidget(
          _themedHarness(
            theme: AppTheme.dark,
            tickerModeEnabled: false,
            child: FitTrackEnergyPulse(visible: true, enabled: true),
          ),
        );
        expect(pulseController.isTickerModeEnabled, isFalse);
        expect(pulseController.isAnimating, isFalse);

        await tester.pumpWidget(const SizedBox.shrink());
        expect(pulseController.isDisposed, isTrue);
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'handles zero-sized and tightly constrained small layouts without exceptions',
      (tester) async {
        const progress = AlwaysStoppedAnimation<double>(0.3);

        await tester.pumpWidget(
          _themedHarness(
            theme: AppTheme.light,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: const [
                SizedBox.shrink(child: FitTrackEnergyPulse(progress: progress)),
                SizedBox.shrink(
                  child: FitTrackFloatingParticles(progress: progress),
                ),
                SizedBox.shrink(
                  child: FitTrackFlowingLines(progress: progress),
                ),
                SizedBox.shrink(
                  child: FitTrackHeartRateRings(progress: progress),
                ),
                SizedBox.shrink(
                  child: FitTrackAnimatedGradient(progress: progress),
                ),
                SizedBox(
                  width: 18,
                  height: 12,
                  child: FitTrackEnergyPulse(progress: progress),
                ),
                SizedBox(
                  width: 18,
                  height: 12,
                  child: FitTrackFloatingParticles(progress: progress),
                ),
                SizedBox(
                  width: 18,
                  height: 12,
                  child: FitTrackFlowingLines(progress: progress),
                ),
                SizedBox(
                  width: 18,
                  height: 12,
                  child: FitTrackHeartRateRings(progress: progress),
                ),
                SizedBox(
                  width: 18,
                  height: 12,
                  child: FitTrackAnimatedGradient(progress: progress),
                ),
              ],
            ),
          ),
        );

        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'wraps standalone style painters in a single RepaintBoundary by default and respects isolateRepaint: false',
      (tester) async {
        const progress = AlwaysStoppedAnimation<double>(0.4);

        await tester.pumpWidget(
          _themedHarness(
            theme: AppTheme.dark,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: const [
                  FitTrackEnergyPulse(progress: progress),
                  FitTrackFloatingParticles(progress: progress),
                  FitTrackFlowingLines(progress: progress),
                  FitTrackHeartRateRings(progress: progress),
                  FitTrackAnimatedGradient(progress: progress),
                  FitTrackEnergyPulse(
                    key: Key('unisolated_pulse'),
                    progress: progress,
                    isolateRepaint: false,
                  ),
                  FitTrackAnimatedGradient(
                    key: Key('unisolated_gradient'),
                    progress: progress,
                    isolateRepaint: false,
                  ),
                ],
              ),
            ),
          ),
        );

        for (final finder in [
          find.byType(FitTrackEnergyPulse).first,
          find.byType(FitTrackFloatingParticles),
          find.byType(FitTrackFlowingLines),
          find.byType(FitTrackHeartRateRings),
          find.byType(FitTrackAnimatedGradient).first,
        ]) {
          expect(
            find.descendant(of: finder, matching: find.byType(RepaintBoundary)),
            findsOneWidget,
          );
        }

        expect(
          find.descendant(
            of: find.byKey(const Key('unisolated_pulse')),
            matching: find.byType(RepaintBoundary),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('unisolated_gradient')),
            matching: find.byType(RepaintBoundary),
          ),
          findsNothing,
        );
      },
    );
  });
}
