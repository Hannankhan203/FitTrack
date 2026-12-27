import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fittrack/core/motion/fit_track_entrance.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';

void main() {
  group('FitTrackViewportEntranceHost', () {
    testWidgets(
      'waits until scrolled into enclosing viewport and never replays',
      (tester) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          FitTrackMotionScope(
            config: const FitTrackMotionConfig(reducedMotion: false),
            child: MaterialApp(
              home: Scaffold(
                body: SingleChildScrollView(
                  controller: controller,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: 900),
                      FitTrackViewportEntranceHost(
                        initialDelay: const Duration(milliseconds: 55),
                        child: FitTrackEntranceItem(
                          offsetY: 10.0,
                          child: SizedBox(
                            key: const Key('deferred_target'),
                            height: 120,
                          ),
                        ),
                      ),
                      const SizedBox(height: 900),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.pump(const Duration(milliseconds: 1000));
        double currentOpacity() => tester
            .widget<FadeTransition>(
              find
                  .descendant(
                    of: find.byType(FitTrackViewportEntranceHost),
                    matching: find.byType(FadeTransition),
                  )
                  .first,
            )
            .opacity
            .value;
        expect(currentOpacity(), 0.0);

        // Reveal target by scrolling it into view: initialDelay is skipped once revealed by scroll.
        controller.jumpTo(750);
        await tester.pump();
        expect(currentOpacity(), 0.0);

        // Advance one zero-duration frame so the post-frame-started ticker anchors its start time.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));
        expect(currentOpacity(), greaterThan(0.0));
        expect(currentOpacity(), lessThan(1.0));

        await tester.pump(const Duration(milliseconds: 300));
        expect(currentOpacity(), 1.0);

        // Scrolling out and back in never replays the settled entrance.
        controller.jumpTo(0);
        await tester.pump();
        controller.jumpTo(750);
        await tester.pump();
        expect(currentOpacity(), 1.0);
      },
    );

    testWidgets(
      'tracks animateBodyOnly when ready flips false -> true onscreen vs offscreen',
      (tester) async {
        Widget buildHarness({required bool ready, required bool offscreen}) {
          return FitTrackMotionScope(
            config: const FitTrackMotionConfig(reducedMotion: false),
            child: MaterialApp(
              home: Scaffold(
                body: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (offscreen) const SizedBox(height: 1000),
                      FitTrackViewportEntranceHost(
                        ready: ready,
                        builder: (context, animateBodyOnly) => Text(
                          'animateBodyOnly=$animateBodyOnly',
                          key: const Key('mode_probe'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }

        // Case A: In viewport while not ready -> keeps animateBodyOnly=true once ready arrives.
        await tester.pumpWidget(buildHarness(ready: false, offscreen: false));
        expect(find.text('animateBodyOnly=true'), findsOneWidget);
        await tester.pumpWidget(buildHarness(ready: true, offscreen: false));
        expect(find.text('animateBodyOnly=true'), findsOneWidget);

        // Case B: Offscreen while not ready -> switches to animateBodyOnly=false once ready offscreen.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(buildHarness(ready: false, offscreen: true));
        await tester.pumpWidget(buildHarness(ready: true, offscreen: true));
        expect(find.text('animateBodyOnly=false'), findsOneWidget);
      },
    );

    testWidgets('honors nested viewport clipping and route push visibility', (
      tester,
    ) async {
      final navigatorKey = GlobalKey<NavigatorState>();
      final horizontalController = ScrollController();
      addTearDown(horizontalController.dispose);

      await tester.pumpWidget(
        FitTrackMotionScope(
          config: const FitTrackMotionConfig(reducedMotion: false),
          child: MaterialApp(
            navigatorKey: navigatorKey,
            home: Scaffold(
              body: SizedBox(
                height: 200,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  controller: horizontalController,
                  child: Row(
                    children: [
                      const SizedBox(width: 950),
                      SizedBox(
                        width: 150,
                        child: FitTrackViewportEntranceHost(
                          child: const FitTrackEntranceItem(
                            offsetY: 10.0,
                            child: SizedBox(width: 120, height: 120),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 500));
      double opacity() => tester
          .widget<FadeTransition>(
            find
                .descendant(
                  of: find.byType(
                    FitTrackViewportEntranceHost,
                    skipOffstage: false,
                  ),
                  matching: find.byType(FadeTransition, skipOffstage: false),
                )
                .first,
          )
          .opacity
          .value;
      expect(opacity(), 0.0);

      // Push an opaque route before scrolling -> background route is non-current so entrance stays paused.
      unawaited(
        navigatorKey.currentState!.push(
          MaterialPageRoute<void>(builder: (_) => const SizedBox.shrink()),
        ),
      );
      await tester.pumpAndSettle();
      horizontalController.jumpTo(700);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(opacity(), 0.0);

      // Pop back to current route -> now visible in both route & viewport -> animates to 1.0.
      navigatorKey.currentState!.pop();
      await tester.pumpAndSettle();
      expect(opacity(), 1.0);
    });

    testWidgets(
      'cancels pending initialDelay timer cleanly on hide or dispose',
      (tester) async {
        await tester.pumpWidget(
          const FitTrackMotionScope(
            config: FitTrackMotionConfig(reducedMotion: false),
            child: MaterialApp(
              home: FitTrackViewportEntranceHost(
                initialDelay: Duration(milliseconds: 250),
                child: FitTrackEntranceItem(
                  offsetY: 10.0,
                  child: SizedBox(width: 100, height: 100),
                ),
              ),
            ),
          ),
        );

        // Hide before initialDelay elapses -> timer must cancel without starting.
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pumpWidget(
          const FitTrackMotionScope(
            config: FitTrackMotionConfig(reducedMotion: false),
            child: MaterialApp(
              home: FitTrackViewportEntranceHost(
                visible: false,
                initialDelay: Duration(milliseconds: 250),
                child: FitTrackEntranceItem(
                  offsetY: 10.0,
                  child: SizedBox(width: 100, height: 100),
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 500));
        expect(
          tester
              .widget<FadeTransition>(
                find.descendant(
                  of: find.byType(FitTrackViewportEntranceHost),
                  matching: find.byType(FadeTransition),
                ),
              )
              .opacity
              .value,
          0.0,
        );

        // Reveal again and dispose mid-delay -> no pending timer exceptions.
        await tester.pumpWidget(
          const FitTrackMotionScope(
            config: FitTrackMotionConfig(reducedMotion: false),
            child: MaterialApp(
              home: FitTrackViewportEntranceHost(
                visible: true,
                initialDelay: Duration(milliseconds: 250),
                child: FitTrackEntranceItem(
                  offsetY: 10.0,
                  child: SizedBox(width: 100, height: 100),
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pumpWidget(const SizedBox.shrink());
        expect(tester.takeException(), isNull);
      },
    );
  });
}
