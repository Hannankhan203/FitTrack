import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_theme.dart';
import 'package:fittrack/shared/widgets/app_progress_indicator.dart';
import 'package:fittrack/shared/widgets/fit_track_animated_progress.dart';

Widget _host(
  Widget child, {
  FitTrackMotionConfig? motionConfig,
  bool disableAnimations = false,
  bool tickerEnabled = true,
}) {
  Widget content = TickerMode(enabled: tickerEnabled, child: child);
  if (motionConfig != null) {
    content = FitTrackMotionScope(config: motionConfig, child: content);
  }
  return MaterialApp(
    theme: AppTheme.light,
    builder: (context, inner) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        disableAnimations: disableAnimations,
      ),
      child: inner ?? const SizedBox.shrink(),
    ),
    home: Scaffold(body: Center(child: content)),
  );
}

void main() {
  testWidgets(
    'FitTrackAnimatedLinearProgress avoids initial zero animation, interpolates smoothly, and retargets mid-flight',
    (tester) async {
      const indicatorKey = Key('linear_progress');

      await tester.pumpWidget(
        _host(
          const FitTrackAnimatedLinearProgress(
            indicatorKey: indicatorKey,
            value: 0.4,
          ),
        ),
      );
      await tester.pump();
      expect(
        tester.widget<LinearProgressIndicator>(find.byKey(indicatorKey)).value,
        0.4,
      );

      // Update from 0.4 -> 0.8 and sample mid-flight.
      await tester.pumpWidget(
        _host(
          const FitTrackAnimatedLinearProgress(
            indicatorKey: indicatorKey,
            value: 0.8,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 130));
      final midFlight = tester
          .widget<LinearProgressIndicator>(find.byKey(indicatorKey))
          .value!;
      expect(midFlight, greaterThan(0.4));
      expect(midFlight, lessThan(0.8));

      // Rapid retarget mid-flight from current value to 0.95 must not restart from 0 or 0.4.
      await tester.pumpWidget(
        _host(
          const FitTrackAnimatedLinearProgress(
            indicatorKey: indicatorKey,
            value: 0.95,
          ),
        ),
      );
      await tester.pump();
      final afterRetarget = tester
          .widget<LinearProgressIndicator>(find.byKey(indicatorKey))
          .value!;
      expect(afterRetarget, closeTo(midFlight, 0.02));
      expect(afterRetarget, greaterThan(0.4));

      await tester.pump(FitTrackMotion.normal);
      await tester.pump(const Duration(milliseconds: 20));
      expect(
        tester.widget<LinearProgressIndicator>(find.byKey(indicatorKey)).value,
        closeTo(0.95, 1e-6),
      );
    },
  );

  testWidgets(
    'FitTrackAnimatedLinearProgress honors initialFromValue, resetKey, clamping, and non-finite inputs',
    (tester) async {
      const indicatorKey = Key('clamped_linear');

      await tester.pumpWidget(
        _host(
          const FitTrackAnimatedLinearProgress(
            indicatorKey: indicatorKey,
            value: 0.5,
            initialFromValue: 0.1,
            resetKey: 'day-1',
          ),
        ),
      );
      await tester.pump();
      expect(
        tester.widget<LinearProgressIndicator>(find.byKey(indicatorKey)).value,
        closeTo(0.1, 1e-6),
      );
      await tester.pump(const Duration(milliseconds: 130));
      final initialMid = tester
          .widget<LinearProgressIndicator>(find.byKey(indicatorKey))
          .value!;
      expect(initialMid, greaterThan(0.1));
      expect(initialMid, lessThan(0.5));

      // Changing resetKey snaps directly to new target when initialFromValue is omitted.
      await tester.pumpWidget(
        _host(
          const FitTrackAnimatedLinearProgress(
            indicatorKey: indicatorKey,
            value: 1.8,
            resetKey: 'day-2',
          ),
        ),
      );
      await tester.pump();
      expect(
        tester.widget<LinearProgressIndicator>(find.byKey(indicatorKey)).value,
        1.0,
      );

      // Non-finite and negative values normalize safely to 0.0.
      await tester.pumpWidget(
        _host(
          const FitTrackAnimatedLinearProgress(
            indicatorKey: indicatorKey,
            value: double.nan,
            resetKey: 'day-3',
          ),
        ),
      );
      await tester.pump();
      expect(
        tester.widget<LinearProgressIndicator>(find.byKey(indicatorKey)).value,
        0.0,
      );

      await tester.pumpWidget(
        _host(
          const FitTrackAnimatedLinearProgress(
            indicatorKey: indicatorKey,
            value: -0.4,
            resetKey: 'day-4',
          ),
        ),
      );
      await tester.pump();
      expect(
        tester.widget<LinearProgressIndicator>(find.byKey(indicatorKey)).value,
        0.0,
      );
    },
  );

  testWidgets(
    'FitTrackAnimatedCircularProgress and AppProgressIndicator animate cleanly and skip restart on unrelated rebuilds',
    (tester) async {
      const circularKey = Key('circular_progress');
      await tester.pumpWidget(
        _host(
          const AppProgressIndicator(
            semanticsLabel: 'Goal progress',
            style: ProgressIndicatorStyle.circular,
            indicatorKey: circularKey,
            progress: 0.25,
          ),
        ),
      );
      await tester.pump();
      expect(
        tester.widget<CircularProgressIndicator>(find.byKey(circularKey)).value,
        0.25,
      );

      await tester.pumpWidget(
        _host(
          const AppProgressIndicator(
            semanticsLabel: 'Goal progress',
            style: ProgressIndicatorStyle.circular,
            indicatorKey: circularKey,
            progress: 0.75,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 130));
      final firstMid = tester
          .widget<CircularProgressIndicator>(find.byKey(circularKey))
          .value!;
      expect(firstMid, greaterThan(0.25));
      expect(firstMid, lessThan(0.75));

      // Rebuild with identical progress value but different semantics label does not restart animation.
      await tester.pumpWidget(
        _host(
          const AppProgressIndicator(
            semanticsLabel: 'Goal progress updated label',
            style: ProgressIndicatorStyle.circular,
            indicatorKey: circularKey,
            progress: 0.75,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 60));
      final continued = tester
          .widget<CircularProgressIndicator>(find.byKey(circularKey))
          .value!;
      expect(continued, greaterThan(firstMid));

      await tester.pump(FitTrackMotion.normal);
      await tester.pump(const Duration(milliseconds: 20));
      expect(
        tester.widget<CircularProgressIndicator>(find.byKey(circularKey)).value,
        closeTo(0.75, 1e-6),
      );
    },
  );

  testWidgets(
    'reduced motion and disabled TickerMode snap immediately including mid-flight toggles',
    (tester) async {
      const linearKey = Key('snap_linear');
      const numberKey = Key('snap_number');

      // FitTrackMotionScope reduced motion snaps on update.
      await tester.pumpWidget(
        _host(
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const FitTrackAnimatedLinearProgress(
                indicatorKey: linearKey,
                value: 0.2,
              ),
              FitTrackAnimatedNumber(
                value: 200,
                builder: (_, v) => Text('${v.round()}', key: numberKey),
              ),
            ],
          ),
          motionConfig: const FitTrackMotionConfig(reducedMotion: true),
        ),
      );
      await tester.pump();
      await tester.pumpWidget(
        _host(
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const FitTrackAnimatedLinearProgress(
                indicatorKey: linearKey,
                value: 0.9,
              ),
              FitTrackAnimatedNumber(
                value: 900,
                builder: (_, v) => Text('${v.round()}', key: numberKey),
              ),
            ],
          ),
          motionConfig: const FitTrackMotionConfig(reducedMotion: true),
        ),
      );
      await tester.pump();
      expect(
        tester.widget<LinearProgressIndicator>(find.byKey(linearKey)).value,
        0.9,
      );
      expect(tester.widget<Text>(find.byKey(numberKey)).data, '900');

      // MediaQuery.disableAnimations snaps mid-flight.
      await tester.pumpWidget(
        _host(
          const FitTrackAnimatedLinearProgress(
            indicatorKey: linearKey,
            value: 0.1,
            resetKey: 'mq',
          ),
        ),
      );
      await tester.pump();
      await tester.pumpWidget(
        _host(
          const FitTrackAnimatedLinearProgress(
            indicatorKey: linearKey,
            value: 0.85,
            resetKey: 'mq',
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 80));
      expect(
        tester.widget<LinearProgressIndicator>(find.byKey(linearKey)).value!,
        lessThan(0.85),
      );
      await tester.pumpWidget(
        _host(
          const FitTrackAnimatedLinearProgress(
            indicatorKey: linearKey,
            value: 0.85,
            resetKey: 'mq',
          ),
          disableAnimations: true,
        ),
      );
      await tester.pump();
      expect(
        tester.widget<LinearProgressIndicator>(find.byKey(linearKey)).value,
        0.85,
      );

      // TickerMode(enabled: false) snaps immediately and does not stay stuck after re-enable.
      await tester.pumpWidget(
        _host(
          const FitTrackAnimatedLinearProgress(
            indicatorKey: linearKey,
            value: 0.2,
            resetKey: 'tm',
          ),
          tickerEnabled: false,
        ),
      );
      await tester.pump();
      await tester.pumpWidget(
        _host(
          const FitTrackAnimatedLinearProgress(
            indicatorKey: linearKey,
            value: 0.7,
            resetKey: 'tm',
          ),
          tickerEnabled: false,
        ),
      );
      await tester.pump();
      expect(
        tester.widget<LinearProgressIndicator>(find.byKey(linearKey)).value,
        0.7,
      );
      await tester.pumpWidget(
        _host(
          const FitTrackAnimatedLinearProgress(
            indicatorKey: linearKey,
            value: 0.7,
            resetKey: 'tm',
          ),
          tickerEnabled: true,
        ),
      );
      await tester.pump();
      expect(
        tester.widget<LinearProgressIndicator>(find.byKey(linearKey)).value,
        0.7,
      );
    },
  );

  testWidgets(
    'FitTrackAnimatedStateSwitch uses Duration.zero when reduced motion or TickerMode is disabled and disposes cleanly',
    (tester) async {
      await tester.pumpWidget(
        _host(
          const FitTrackAnimatedStateSwitch(
            child: Text('Not met', key: ValueKey('a')),
          ),
          motionConfig: const FitTrackMotionConfig(reducedMotion: true),
        ),
      );
      await tester.pump();
      await tester.pumpWidget(
        _host(
          const FitTrackAnimatedStateSwitch(
            child: Text('Met', key: ValueKey('b')),
          ),
          motionConfig: const FitTrackMotionConfig(reducedMotion: true),
        ),
      );
      await tester.pump();
      expect(find.text('Met'), findsOneWidget);
      expect(find.text('Not met'), findsNothing);

      await tester.pumpWidget(
        _host(
          const FitTrackAnimatedStateSwitch(
            child: Text('Done', key: ValueKey('c')),
          ),
          tickerEnabled: false,
        ),
      );
      await tester.pump();
      expect(find.text('Done'), findsOneWidget);
      expect(find.text('Met'), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );
}
