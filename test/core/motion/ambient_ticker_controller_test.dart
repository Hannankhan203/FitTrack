import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fittrack/core/motion/ambient_ticker_controller.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';

void main() {
  group('AmbientTickerController', () {
    test('holds static fallback before attach and safely ignores post-dispose calls', () {
      final controller = AmbientTickerController(observeAppLifecycle: false);
      addTearDown(controller.dispose);

      expect(controller.isAttached, isFalse);
      expect(controller.isDisposed, isFalse);
      expect(controller.isAnimating, isFalse);
      expect(controller.value, FitTrackMotion.reducedMotionStaticProgress);

      controller.start();
      expect(controller.isActiveIntent, isTrue);
      expect(controller.isAnimating, isFalse);

      controller.pause();
      expect(controller.isPausedManually, isTrue);
      controller.resume();
      expect(controller.isPausedManually, isFalse);
      controller.stop(resetToStatic: true);
      expect(controller.isActiveIntent, isFalse);

      controller.dispose();
      expect(controller.isDisposed, isTrue);

      // Post-dispose calls must remain safe no-ops with zero exceptions.
      controller.start();
      controller.pause();
      controller.resume();
      controller.stop();
      controller.setVisible(false);
      controller.setEnabled(false);
      controller.setReducedMotion(true);
      controller.setTickerModeEnabled(false);
      controller.setDuration(FitTrackMotion.fast);
      controller.setReverse(true);
      controller.configure(visible: true, enabled: true);
      controller.didChangeAppLifecycleState(AppLifecycleState.paused);
      controller.didChangeAppLifecycleState(AppLifecycleState.resumed);
      controller.dispose();
    });

    testWidgets(
      'attaches once idempotently to SingleTickerProviderStateMixin and supports start, pause, resume, stop, and reverse',
      (tester) async {
        late AmbientTickerController controller;
        late TickerProvider tickerProvider;

        await tester.pumpWidget(
          _SingleTickerHarness(
            onReady: (vsync) {
              tickerProvider = vsync;
              controller = AmbientTickerController(
                vsync: vsync,
                duration: const Duration(milliseconds: 1000),
                reverse: true,
              );
            },
            onDispose: () => controller.dispose(),
          ),
        );

        expect(controller.isAttached, isTrue);
        expect(controller.isAnimating, isFalse);

        // Re-attaching with the same SingleTickerProviderStateMixin must not
        // allocate a second ticker or throw.
        controller.attach(tickerProvider);
        expect(controller.isAttached, isTrue);

        controller.start();
        expect(controller.isAnimating, isTrue);

        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        final afterForwardTick = controller.value;
        expect(
          afterForwardTick,
          greaterThan(FitTrackMotion.reducedMotionStaticProgress),
        );

        await tester.pump(const Duration(milliseconds: 500));
        final afterPeak = controller.value;
        expect(controller.reverse, isTrue);
        expect(afterPeak, greaterThan(0.7));

        await tester.pump(const Duration(milliseconds: 300));
        final afterReverseLeg = controller.value;
        expect(afterReverseLeg, lessThan(afterPeak));
        expect(afterReverseLeg, inInclusiveRange(0.0, 1.0));

        controller.pause();
        expect(controller.isAnimating, isFalse);
        expect(controller.isPausedManually, isTrue);
        final pausedValue = controller.value;

        await tester.pump(const Duration(milliseconds: 300));
        expect(controller.value, pausedValue);

        controller.resume();
        expect(controller.isAnimating, isTrue);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(controller.value, isNot(pausedValue));

        controller.stop(resetToStatic: true);
        expect(controller.isAnimating, isFalse);
        expect(controller.isActiveIntent, isFalse);
        expect(controller.value, FitTrackMotion.reducedMotionStaticProgress);

        // resume() alone does not restart an explicitly stopped controller.
        controller.resume();
        expect(controller.isAnimating, isFalse);

        controller.dispose();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        expect(tester.binding.hasScheduledFrame, isFalse);
      },
    );

    testWidgets(
      'pauses and resumes cleanly across AppLifecycleState transitions',
      (tester) async {
        late AmbientTickerController controller;
        addTearDown(() {
          switch (tester.binding.lifecycleState) {
            case AppLifecycleState.paused:
              tester.binding.handleAppLifecycleStateChanged(
                AppLifecycleState.hidden,
              );
              tester.binding.handleAppLifecycleStateChanged(
                AppLifecycleState.inactive,
              );
              tester.binding.handleAppLifecycleStateChanged(
                AppLifecycleState.resumed,
              );
            case AppLifecycleState.hidden:
              tester.binding.handleAppLifecycleStateChanged(
                AppLifecycleState.inactive,
              );
              tester.binding.handleAppLifecycleStateChanged(
                AppLifecycleState.resumed,
              );
            case AppLifecycleState.inactive:
              tester.binding.handleAppLifecycleStateChanged(
                AppLifecycleState.resumed,
              );
            case AppLifecycleState.detached:
            case AppLifecycleState.resumed:
            case null:
              break;
          }
        });

        await tester.pumpWidget(
          _SingleTickerHarness(
            onReady: (vsync) {
              controller = AmbientTickerController(
                vsync: vsync,
                duration: const Duration(milliseconds: 1000),
              )..start();
            },
            onDispose: () => controller.dispose(),
          ),
        );

        await tester.pump();
        expect(controller.isAnimating, isTrue);

        for (final inactiveState in const [
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
        ]) {
          tester.binding.handleAppLifecycleStateChanged(inactiveState);
          await tester.pump();
          expect(controller.isAppForeground, isFalse);
          expect(controller.isAnimating, isFalse);
        }

        for (final resumeState in const [
          AppLifecycleState.hidden,
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ]) {
          tester.binding.handleAppLifecycleStateChanged(resumeState);
        }
        await tester.pump();
        expect(controller.isAppForeground, isTrue);
        expect(controller.isAnimating, isTrue);
        final resumedValue = controller.value;
        await tester.pump(const Duration(milliseconds: 200));
        expect(controller.value, isNot(resumedValue));

        controller.didChangeAppLifecycleState(AppLifecycleState.detached);
        expect(controller.isAppForeground, isFalse);
        expect(controller.isAnimating, isFalse);
        controller.didChangeAppLifecycleState(AppLifecycleState.resumed);
        await tester.pump();
        expect(controller.isAppForeground, isTrue);
        expect(controller.isAnimating, isTrue);

        // Must stay paused on resume if hidden or reduced motion is active.
        controller.setVisible(false);
        expect(controller.isAnimating, isFalse);
        for (final state in const [
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
          AppLifecycleState.hidden,
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ]) {
          tester.binding.handleAppLifecycleStateChanged(state);
        }
        await tester.pump();
        expect(controller.isAnimating, isFalse);

        controller.setVisible(true);
        expect(controller.isAnimating, isTrue);

        controller.pause();
        expect(controller.isAnimating, isFalse);
        for (final state in const [
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
          AppLifecycleState.hidden,
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ]) {
          tester.binding.handleAppLifecycleStateChanged(state);
        }
        await tester.pump();
        expect(controller.isAnimating, isFalse);

        controller.dispose();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        expect(tester.binding.hasScheduledFrame, isFalse);
      },
    );

    testWidgets(
      'handles rapid visible and enabled toggling without ticker leaks',
      (tester) async {
        late AmbientTickerController controller;

        await tester.pumpWidget(
          _SingleTickerHarness(
            onReady: (vsync) {
              controller = AmbientTickerController(
                vsync: vsync,
                duration: const Duration(milliseconds: 800),
              )..start();
            },
            onDispose: () => controller.dispose(),
          ),
        );

        for (var i = 0; i < 6; i++) {
          controller.setVisible(i.isEven);
          controller.setEnabled(i % 3 != 0);
          await tester.pump(const Duration(milliseconds: 50));
        }

        controller.configure(visible: true, enabled: true);
        expect(controller.isAnimating, isTrue);

        controller.setVisible(false);
        expect(controller.isAnimating, isFalse);

        controller.dispose();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        expect(tester.binding.hasScheduledFrame, isFalse);
      },
    );
  });

  group('AmbientMotionHost and AmbientMotionScope', () {
    testWidgets(
      'responds dynamically to MediaQuery.disableAnimations and TickerMode without leaking tickers on dispose',
      (tester) async {
        AmbientTickerController? scopedController;

        Widget buildHost({
          required bool disableAnimations,
          required bool tickerModeEnabled,
          bool visible = true,
          bool enabled = true,
        }) {
          return MediaQuery(
            data: MediaQueryData(disableAnimations: disableAnimations),
            child: TickerMode(
              enabled: tickerModeEnabled,
              child: AmbientMotionHost(
                visible: visible,
                enabled: enabled,
                duration: const Duration(milliseconds: 1000),
                builder: (context, progress) {
                  scopedController = AmbientMotionScope.maybeControllerOf(
                    context,
                  );
                  return CustomPaint(painter: _StubPainter(progress));
                },
              ),
            ),
          );
        }

        await tester.pumpWidget(
          buildHost(disableAnimations: false, tickerModeEnabled: true),
        );
        expect(scopedController, isNotNull);
        expect(scopedController!.isAnimating, isTrue);

        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        final animatedValue = scopedController!.value;
        expect(
          animatedValue,
          isNot(FitTrackMotion.reducedMotionStaticProgress),
        );

        // Toggling MediaQuery.disableAnimations stops motion at static fallback.
        await tester.pumpWidget(
          buildHost(disableAnimations: true, tickerModeEnabled: true),
        );
        expect(scopedController!.isReducedMotion, isTrue);
        expect(scopedController!.isAnimating, isFalse);
        expect(
          scopedController!.value,
          FitTrackMotion.reducedMotionStaticProgress,
        );

        // Restoring disableAnimations=false resumes continuous motion.
        await tester.pumpWidget(
          buildHost(disableAnimations: false, tickerModeEnabled: true),
        );
        expect(scopedController!.isReducedMotion, isFalse);
        expect(scopedController!.isAnimating, isTrue);

        // Disabling TickerMode (e.g. inactive IndexedStack tab) stops ticking.
        await tester.pumpWidget(
          buildHost(disableAnimations: false, tickerModeEnabled: false),
        );
        expect(scopedController!.isTickerModeEnabled, isFalse);
        expect(scopedController!.isAnimating, isFalse);

        // Disposing while TickerMode is disabled cleans up with zero assertions.
        await tester.pumpWidget(const SizedBox.shrink());
        expect(scopedController!.isDisposed, isTrue);
        await tester.pump();
        expect(tester.binding.hasScheduledFrame, isFalse);
      },
    );

    testWidgets(
      'shares a single controller progress across multiple child painters without rebuilding the host',
      (tester) async {
        var hostBuilds = 0;
        var listenerCalls = 0;
        Animation<double>? sharedA;
        Animation<double>? sharedB;

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(disableAnimations: false),
            child: AmbientMotionHost(
              duration: const Duration(milliseconds: 1000),
              child: Builder(
                builder: (context) {
                  hostBuilds++;
                  sharedA = AmbientMotionScope.maybeProgressOf(context);
                  return Builder(
                    builder: (innerContext) {
                      sharedB = AmbientMotionScope.maybeProgressOf(
                        innerContext,
                      );
                      return CustomPaint(painter: _StubPainter(sharedB!));
                    },
                  );
                },
              ),
            ),
          ),
        );

        expect(sharedA, isNotNull);
        expect(identical(sharedA, sharedB), isTrue);
        sharedA!.addListener(() => listenerCalls++);

        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump(const Duration(milliseconds: 100));

        expect(hostBuilds, 1);
        expect(listenerCalls, greaterThanOrEqualTo(2));

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        expect(tester.binding.hasScheduledFrame, isFalse);
      },
    );
  });
}

class _SingleTickerHarness extends StatefulWidget {
  const _SingleTickerHarness({required this.onReady, this.onDispose});

  final ValueChanged<TickerProvider> onReady;
  final VoidCallback? onDispose;

  @override
  State<_SingleTickerHarness> createState() => _SingleTickerHarnessState();
}

class _SingleTickerHarnessState extends State<_SingleTickerHarness>
    with SingleTickerProviderStateMixin {
  @override
  void initState() {
    super.initState();
    widget.onReady(this);
  }

  @override
  void dispose() {
    widget.onDispose?.call();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

class _StubPainter extends CustomPainter {
  _StubPainter(this.progress) : super(repaint: progress);

  final Animation<double> progress;

  @override
  void paint(Canvas canvas, Size size) {}

  @override
  bool shouldRepaint(covariant _StubPainter oldDelegate) {
    return oldDelegate.progress != progress;
  }
}
