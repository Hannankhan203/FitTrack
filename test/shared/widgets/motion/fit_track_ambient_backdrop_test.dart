import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fittrack/core/motion/ambient_ticker_controller.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_colors.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/core/motion/fit_track_ambient_backdrop.dart';
import 'package:fittrack/core/motion/fit_track_animated_gradient.dart';
import 'package:fittrack/core/motion/fit_track_energy_pulse.dart';
import 'package:fittrack/core/motion/fit_track_floating_particles.dart';
import 'package:fittrack/core/motion/fit_track_flowing_lines.dart';
import 'package:fittrack/core/motion/fit_track_heart_rate_rings.dart';

Widget _backdropHarness({
  required ThemeData theme,
  required Widget child,
  bool disableAnimations = false,
  bool tickerModeEnabled = true,
}) {
  return MaterialApp(
    theme: theme,
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: disableAnimations),
      child: TickerMode(
        enabled: tickerModeEnabled,
        child: Scaffold(body: Center(child: child)),
      ),
    ),
  );
}

void main() {
  group('FitTrackAmbientBackdrop', () {
    testWidgets(
      'does not enable decorative styles by default and supports static backgrounds',
      (tester) async {
        await tester.pumpWidget(
          _backdropHarness(
            theme: AppTheme.light,
            child: const FitTrackAmbientBackdrop(
              staticBackgroundColor: AppColors.lightSurface,
              borderRadius: BorderRadius.all(Radius.circular(20)),
              padding: EdgeInsets.all(16),
              child: Text('Plain content'),
            ),
          ),
        );

        expect(find.text('Plain content'), findsOneWidget);
        expect(find.byType(AmbientMotionHost), findsNothing);
        expect(find.byType(FitTrackEnergyPulse), findsNothing);
        expect(find.byType(FitTrackFloatingParticles), findsNothing);
        expect(find.byType(FitTrackFlowingLines), findsNothing);
        expect(find.byType(FitTrackHeartRateRings), findsNothing);
        expect(find.byType(FitTrackAnimatedGradient), findsNothing);
        expect(find.byType(ClipRRect), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'shares one AmbientMotionHost across primary and secondary styles without rebuilding foreground content',
      (tester) async {
        var foregroundBuilds = 0;

        await tester.pumpWidget(
          _backdropHarness(
            theme: AppTheme.dark,
            child: SizedBox(
              width: 320,
              height: 160,
              child: FitTrackAmbientBackdrop(
                primaryStyle: FitTrackAmbientStyle.animatedGradient,
                secondaryStyle: FitTrackAmbientStyle.floatingParticles,
                borderRadius: const BorderRadius.all(Radius.circular(20)),
                child: Builder(
                  builder: (context) {
                    foregroundBuilds++;
                    return const Center(child: Text('Header title'));
                  },
                ),
              ),
            ),
          ),
        );

        // Two styles share a single AmbientMotionHost controller.
        expect(find.byType(AmbientMotionHost), findsOneWidget);
        expect(find.byType(FitTrackAnimatedGradient), findsOneWidget);
        expect(find.byType(FitTrackFloatingParticles), findsOneWidget);
        expect(foregroundBuilds, 1);

        final gradientContext = tester.element(
          find.byType(FitTrackAnimatedGradient),
        );
        final sharedController = AmbientMotionScope.maybeControllerOf(
          gradientContext,
        );
        expect(sharedController, isNotNull);
        expect(sharedController!.isAnimating, isTrue);

        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump(const Duration(milliseconds: 200));

        // Continuous ticker frames never rebuild the foreground child subtree.
        expect(foregroundBuilds, 1);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        expect(sharedController.isDisposed, isTrue);
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'passes pointer events through to interactive foreground controls and excludes decorative semantics',
      (tester) async {
        var tapCount = 0;

        await tester.pumpWidget(
          _backdropHarness(
            theme: AppTheme.dark,
            child: SizedBox(
              width: 280,
              height: 140,
              child: FitTrackAmbientBackdrop(
                primaryStyle: FitTrackAmbientStyle.flowingLines,
                secondaryStyle: FitTrackAmbientStyle.heartRateRings,
                progress: const AlwaysStoppedAnimation<double>(0.35),
                child: Center(
                  child: ElevatedButton(
                    onPressed: () => tapCount++,
                    child: const Text('Start Workout'),
                  ),
                ),
              ),
            ),
          ),
        );

        expect(find.byType(AmbientMotionHost), findsNothing);
        expect(find.byType(FitTrackFlowingLines), findsOneWidget);
        expect(find.byType(FitTrackHeartRateRings), findsOneWidget);

        await tester.tap(find.text('Start Workout'));
        await tester.pump();
        expect(tapCount, 1);
      },
    );

    testWidgets(
      'respects reduced motion, hidden/disabled gates, TickerMode, and zero-sized bounds',
      (tester) async {
        Widget buildBackdrop({
          bool disableAnimations = false,
          bool tickerModeEnabled = true,
          bool visible = true,
          bool enabled = true,
        }) {
          return _backdropHarness(
            theme: AppTheme.light,
            disableAnimations: disableAnimations,
            tickerModeEnabled: tickerModeEnabled,
            child: FitTrackAmbientBackdrop(
              primaryStyle: FitTrackAmbientStyle.energyPulse,
              visible: visible,
              enabled: enabled,
              child: const SizedBox(
                width: 200,
                height: 100,
                child: Center(child: Text('Activity')),
              ),
            ),
          );
        }

        await tester.pumpWidget(buildBackdrop());
        final controller = AmbientMotionScope.maybeControllerOf(
          tester.element(find.byType(FitTrackEnergyPulse)),
        );
        expect(controller, isNotNull);
        expect(controller!.isAnimating, isTrue);

        await tester.pumpWidget(buildBackdrop(disableAnimations: true));
        expect(controller.isReducedMotion, isTrue);
        expect(controller.isAnimating, isFalse);
        expect(controller.value, FitTrackMotion.reducedMotionStaticProgress);

        await tester.pumpWidget(buildBackdrop(visible: false));
        expect(controller.isAnimating, isFalse);

        await tester.pumpWidget(buildBackdrop(enabled: false));
        expect(controller.isAnimating, isFalse);

        await tester.pumpWidget(buildBackdrop(tickerModeEnabled: false));
        expect(controller.isAnimating, isFalse);

        // Zero-sized bounds do not throw.
        await tester.pumpWidget(
          _backdropHarness(
            theme: AppTheme.dark,
            child: const SizedBox.shrink(
              child: FitTrackAmbientBackdrop(
                primaryStyle: FitTrackAmbientStyle.energyPulse,
                progress: AlwaysStoppedAnimation<double>(0.25),
                child: SizedBox.shrink(),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'isolates decorative CustomPaint layers in a single RepaintBoundary without wrapping foreground content or nesting duplicate boundaries',
      (tester) async {
        const internalKey = Key('internal_backdrop');
        const hostChildKey = Key('host_child_backdrop');
        const hostBuilderKey = Key('host_builder_backdrop');

        await tester.pumpWidget(
          _backdropHarness(
            theme: AppTheme.dark,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(
                  width: 240,
                  height: 90,
                  child: FitTrackAmbientBackdrop(
                    key: internalKey,
                    primaryStyle: FitTrackAmbientStyle.animatedGradient,
                    secondaryStyle: FitTrackAmbientStyle.flowingLines,
                    child: Center(child: Text('Internal foreground')),
                  ),
                ),
                AmbientMotionHost(
                  isolateRepaint: false,
                  child: const SizedBox(
                    width: 240,
                    height: 90,
                    child: FitTrackAmbientBackdrop(
                      key: hostChildKey,
                      primaryStyle: FitTrackAmbientStyle.animatedGradient,
                      secondaryStyle: FitTrackAmbientStyle.energyPulse,
                      child: Center(child: Text('Scope foreground')),
                    ),
                  ),
                ),
                AmbientMotionHost(
                  isolateRepaint: false,
                  builder: (context, sharedProgress) => SizedBox(
                    width: 240,
                    height: 90,
                    child: FitTrackAmbientBackdrop(
                      key: hostBuilderKey,
                      progress: sharedProgress,
                      primaryStyle: FitTrackAmbientStyle.flowingLines,
                      child: const Center(child: Text('Builder foreground')),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );

        for (final (backdropKey, foregroundText, painterCount) in const [
          (internalKey, 'Internal foreground', 2),
          (hostChildKey, 'Scope foreground', 2),
          (hostBuilderKey, 'Builder foreground', 1),
        ]) {
          final boundaryFinder = find.descendant(
            of: find.byKey(backdropKey),
            matching: find.byType(RepaintBoundary),
          );
          expect(
            boundaryFinder,
            findsOneWidget,
            reason: '$backdropKey should have exactly one decorative boundary',
          );
          expect(
            find.descendant(
              of: boundaryFinder,
              matching: find.byType(CustomPaint),
            ),
            findsNWidgets(painterCount),
          );
          expect(
            find.descendant(
              of: boundaryFinder,
              matching: find.text(foregroundText),
            ),
            findsNothing,
          );
        }

        // Outer AmbientMotionHost(isolateRepaint: false) adds zero extra boundaries
        // around its foreground subtree.
        expect(
          find.descendant(
            of: find.byType(AmbientMotionHost).first,
            matching: find.byType(RepaintBoundary),
          ),
          findsOneWidget,
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );
  });
}
