import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fittrack/core/motion/fit_track_motion.dart';

void main() {
  group('FitTrackMotion tokens', () {
    test('defines strictly ordered positive duration tokens', () {
      expect(FitTrackMotion.micro, greaterThan(Duration.zero));
      expect(FitTrackMotion.fast, greaterThan(FitTrackMotion.micro));
      expect(FitTrackMotion.normal, greaterThan(FitTrackMotion.fast));
      expect(FitTrackMotion.slow, greaterThan(FitTrackMotion.normal));
      expect(FitTrackMotion.ambient, greaterThan(FitTrackMotion.slow));
      expect(FitTrackMotion.ambientPulse, greaterThan(FitTrackMotion.slow));
      expect(
        FitTrackMotion.ambientDrift,
        greaterThanOrEqualTo(FitTrackMotion.ambient),
      );
      expect(FitTrackMotion.reducedMotionDuration, Duration.zero);
    });

    test('defines expected easing curves and ambient defaults', () {
      expect(FitTrackMotion.standard, Curves.easeInOutCubic);
      expect(FitTrackMotion.entrance, Curves.easeOutCubic);
      expect(FitTrackMotion.exit, Curves.easeInCubic);
      expect(FitTrackMotion.ambientCurve, Curves.easeInOutSine);
      expect(FitTrackMotion.emphasized, Curves.easeOutQuart);
      expect(FitTrackMotion.linear, Curves.linear);

      expect(FitTrackMotion.minAmbientIntensity, 0.0);
      expect(
        FitTrackMotion.subtleAmbientIntensity,
        lessThan(FitTrackMotion.defaultAmbientIntensity),
      );
      expect(
        FitTrackMotion.defaultAmbientIntensity,
        lessThanOrEqualTo(FitTrackMotion.maxAmbientIntensity),
      );

      expect(
        FitTrackMotion.calmAmbientSpeed,
        lessThan(FitTrackMotion.defaultAmbientSpeed),
      );
      expect(
        FitTrackMotion.energeticAmbientSpeed,
        greaterThan(FitTrackMotion.defaultAmbientSpeed),
      );
      expect(
        FitTrackMotion.reducedMotionStaticProgress,
        inInclusiveRange(0.0, 1.0),
      );
    });

    test('clamps intensity, speed, static progress, and scales durations', () {
      expect(
        FitTrackMotion.clampIntensity(-1.0),
        FitTrackMotion.minAmbientIntensity,
      );
      expect(
        FitTrackMotion.clampIntensity(5.0),
        FitTrackMotion.maxAmbientIntensity,
      );
      expect(FitTrackMotion.clampSpeed(0.0), FitTrackMotion.minAmbientSpeed);
      expect(FitTrackMotion.clampSpeed(10.0), FitTrackMotion.maxAmbientSpeed);
      expect(FitTrackMotion.clampStaticProgress(-0.5), 0.0);
      expect(FitTrackMotion.clampStaticProgress(2.0), 1.0);

      expect(
        FitTrackMotion.scaledAmbientDuration(Duration.zero, speed: 1.5),
        Duration.zero,
      );
      expect(
        FitTrackMotion.scaledAmbientDuration(
          const Duration(seconds: 10),
          speed: 2.0,
        ),
        const Duration(seconds: 5),
      );
      expect(
        FitTrackMotion.scaledAmbientDuration(
          const Duration(seconds: 10),
          speed: 0.5,
        ),
        const Duration(seconds: 20),
      );
    });
  });

  group('FitTrackMotionConfig and FitTrackMotionScope', () {
    test('supports copyWith, clearReducedMotion, equality, and hashCode', () {
      const base = FitTrackMotionConfig();
      final overridden = base.copyWith(
        reducedMotion: true,
        ambientEnabled: false,
        ambientIntensity: 0.5,
        ambientSpeed: 1.25,
      );

      expect(overridden.reducedMotion, isTrue);
      expect(overridden.ambientEnabled, isFalse);
      expect(overridden.ambientIntensity, 0.5);
      expect(overridden.ambientSpeed, 1.25);
      expect(overridden, isNot(base));

      final cleared = overridden.copyWith(clearReducedMotion: true);
      expect(cleared.reducedMotion, isNull);
      expect(cleared.ambientEnabled, isFalse);

      const equalConfig = FitTrackMotionConfig(
        reducedMotion: true,
        ambientEnabled: false,
        ambientIntensity: 0.5,
        ambientSpeed: 1.25,
      );
      expect(overridden, equalConfig);
      expect(overridden.hashCode, equalConfig.hashCode);
    });

    testWidgets('resolves MediaQuery disableAnimations and scope overrides', (
      tester,
    ) async {
      late bool reducedMotion;
      late Duration resolvedDuration;
      late double resolvedIntensity;
      late bool shouldAnimate;
      late Duration resolvedAmbientDuration;

      Future<void> pumpProbe({
        bool disableAnimations = false,
        bool tickerModeEnabled = true,
        FitTrackMotionConfig? scopeConfig,
        bool visible = true,
        bool enabled = true,
      }) async {
        Widget probe = Builder(
          builder: (context) {
            reducedMotion = FitTrackMotion.isReducedMotion(context);
            resolvedDuration = FitTrackMotion.effectiveDuration(
              context,
              FitTrackMotion.normal,
            );
            resolvedIntensity = FitTrackMotion.effectiveAmbientIntensity(
              context,
              visible: visible,
              enabled: enabled,
            );
            shouldAnimate = FitTrackMotion.shouldAnimateAmbient(
              context,
              visible: visible,
              enabled: enabled,
            );
            resolvedAmbientDuration = FitTrackMotion.resolveAmbientDuration(
              context,
            );
            return const SizedBox.shrink();
          },
        );

        if (scopeConfig != null) {
          probe = FitTrackMotionScope(config: scopeConfig, child: probe);
        }

        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(disableAnimations: disableAnimations),
            child: TickerMode(enabled: tickerModeEnabled, child: probe),
          ),
        );
      }

      await pumpProbe();
      expect(reducedMotion, isFalse);
      expect(resolvedDuration, FitTrackMotion.normal);
      expect(resolvedIntensity, FitTrackMotion.defaultAmbientIntensity);
      expect(shouldAnimate, isTrue);
      expect(resolvedAmbientDuration, FitTrackMotion.ambient);

      await pumpProbe(disableAnimations: true);
      expect(reducedMotion, isTrue);
      expect(resolvedDuration, Duration.zero);
      expect(resolvedIntensity, 0.0);
      expect(shouldAnimate, isFalse);

      await pumpProbe(disableAnimations: false, tickerModeEnabled: false);
      expect(reducedMotion, isFalse);
      expect(shouldAnimate, isFalse);

      await pumpProbe(
        disableAnimations: true,
        scopeConfig: const FitTrackMotionConfig(
          reducedMotion: false,
          ambientIntensity: 0.5,
          ambientSpeed: 2.0,
        ),
      );
      expect(reducedMotion, isFalse);
      expect(resolvedDuration, FitTrackMotion.normal);
      expect(resolvedIntensity, 0.5);
      expect(shouldAnimate, isTrue);
      expect(resolvedAmbientDuration, const Duration(seconds: 5));

      await pumpProbe(
        disableAnimations: false,
        scopeConfig: const FitTrackMotionConfig(ambientEnabled: false),
      );
      expect(resolvedIntensity, 0.0);
      expect(shouldAnimate, isFalse);
    });
  });
}
