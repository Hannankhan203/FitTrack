import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:fittrack/core/motion/ambient_ticker_controller.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_brand_colors.dart';
import 'package:fittrack/core/theme/app_colors.dart';

/// Style D — Purely decorative rhythmic concentric rings inspired by fitness
/// activity cadence.
///
/// Renders a smooth double-beat periodic pulse across structured concentric
/// rings with an optional center node accent. This visual accent is purely
/// decorative and does not represent actual heart-rate measurements or live
/// biometric readings.
class FitTrackHeartRateRings extends StatelessWidget {
  const FitTrackHeartRateRings({
    super.key,
    this.progress,
    this.color,
    this.ringCount = 3,
    this.maxRadius,
    this.intensity = FitTrackMotion.defaultAmbientIntensity,
    this.opacity,
    this.strokeWidth = 1.75,
    this.showCenterAccent = true,
    this.alignment = Alignment.center,
    this.size = const Size.square(120),
    this.duration = FitTrackMotion.ambientPulse,
    this.staticProgress = FitTrackMotion.reducedMotionStaticProgress,
    this.visible = true,
    this.enabled = true,
    this.isolateRepaint = true,
  }) : assert(ringCount >= 2 && ringCount <= 5),
       assert(intensity >= 0.0),
       assert(strokeWidth > 0.0),
       assert(opacity == null || (opacity >= 0.0 && opacity <= 1.0)),
       assert(staticProgress >= 0.0 && staticProgress <= 1.0);

  /// Optional shared animation progress in `[0.0, 1.0]`.
  final Animation<double>? progress;

  /// Ring accent color. Defaults to Electric Lime on dark surfaces and Data
  /// Blue on light surfaces.
  final Color? color;

  /// Number of concentric cadence rings (`2..5`).
  final int ringCount;

  /// Optional outer ring radius in logical pixels.
  final double? maxRadius;

  /// Visual intensity multiplier clamped by [FitTrackMotion.clampIntensity].
  final double intensity;

  /// Optional base peak opacity override.
  final double? opacity;

  /// Ring stroke thickness in logical pixels.
  final double strokeWidth;

  /// Whether to paint a subtle central node inside the innermost ring.
  final bool showCenterAccent;

  /// Origin alignment within the painted bounds.
  final Alignment alignment;

  /// Preferred size when placed under loose constraints.
  final Size size;

  /// Cycle duration used when creating an internal [AmbientMotionHost].
  final Duration duration;

  /// Static progress rendered when reduced motion is active.
  final double staticProgress;

  /// Visibility gate for offscreen or inactive surfaces.
  final bool visible;

  /// Explicit enablement gate.
  final bool enabled;

  /// Whether to wrap this animated layer in its own [RepaintBoundary].
  final bool isolateRepaint;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final scopeConfig = FitTrackMotionScope.maybeOf(context);
    final scopeEnabled = scopeConfig?.ambientEnabled ?? true;
    final effectiveIntensity = FitTrackMotion.clampIntensity(
      intensity *
          (scopeConfig?.ambientIntensity ??
              FitTrackMotion.defaultAmbientIntensity),
    );
    final shouldPaint =
        visible && enabled && scopeEnabled && effectiveIntensity > 0.0;
    final resolvedColor =
        color ??
        (isDark ? context.brandColors.electricLime : AppColors.dataBlue);
    final resolvedOpacity = opacity ?? (isDark ? 0.28 : 0.18);

    final externalProgress =
        progress ?? AmbientMotionScope.maybeProgressOf(context);
    if (externalProgress != null) {
      final reducedMotion = FitTrackMotion.isReducedMotion(context);
      final tickerEnabled = TickerMode.valuesOf(context).enabled;
      final Animation<double> effectiveAnimation;
      if (reducedMotion) {
        effectiveAnimation = AlwaysStoppedAnimation<double>(
          FitTrackMotion.clampStaticProgress(staticProgress),
        );
      } else if (!tickerEnabled || !shouldPaint) {
        effectiveAnimation = AlwaysStoppedAnimation<double>(
          externalProgress.value,
        );
      } else {
        effectiveAnimation = externalProgress;
      }

      final paint = CustomPaint(
        size: size,
        painter: _FitTrackHeartRateRingsPainter(
          progress: effectiveAnimation,
          color: resolvedColor,
          ringCount: ringCount,
          maxRadius: maxRadius,
          intensity: effectiveIntensity,
          baseOpacity: resolvedOpacity,
          strokeWidth: strokeWidth,
          showCenterAccent: showCenterAccent,
          alignment: alignment,
          shouldPaint: shouldPaint,
        ),
      );
      if (!isolateRepaint) {
        return paint;
      }
      return RepaintBoundary(child: paint);
    }

    return AmbientMotionHost(
      visible: visible,
      enabled: enabled,
      duration: duration,
      staticProgress: staticProgress,
      isolateRepaint: isolateRepaint,
      builder: (context, sharedProgress) => CustomPaint(
        size: size,
        painter: _FitTrackHeartRateRingsPainter(
          progress: sharedProgress,
          color: resolvedColor,
          ringCount: ringCount,
          maxRadius: maxRadius,
          intensity: effectiveIntensity,
          baseOpacity: resolvedOpacity,
          strokeWidth: strokeWidth,
          showCenterAccent: showCenterAccent,
          alignment: alignment,
          shouldPaint: shouldPaint,
        ),
      ),
    );
  }
}

class _FitTrackHeartRateRingsPainter extends CustomPainter {
  _FitTrackHeartRateRingsPainter({
    required this.progress,
    required this.color,
    required this.ringCount,
    required this.maxRadius,
    required this.intensity,
    required this.baseOpacity,
    required this.strokeWidth,
    required this.showCenterAccent,
    required this.alignment,
    required this.shouldPaint,
  }) : super(repaint: progress);

  final Animation<double> progress;
  final Color color;
  final int ringCount;
  final double? maxRadius;
  final double intensity;
  final double baseOpacity;
  final double strokeWidth;
  final bool showCenterAccent;
  final Alignment alignment;
  final bool shouldPaint;

  @override
  void paint(Canvas canvas, Size size) {
    if (!shouldPaint ||
        size.isEmpty ||
        intensity <= 0.0 ||
        baseOpacity <= 0.0) {
      return;
    }

    final bounds = Offset.zero & size;
    final center = alignment.alongSize(size);
    final outerLimit = math.max(4.0, maxRadius ?? (size.shortestSide * 0.44));
    final t = progress.value.clamp(0.0, 1.0);

    // Strictly periodic double-beat envelope (`f(0) == f(1)`).
    final s1 = math.sin(math.pi * (t - 0.22));
    final s2 = math.sin(math.pi * (t - 0.40));
    final beatEnvelope =
        (0.90 * math.exp(-38.0 * s1 * s1) + 0.52 * math.exp(-44.0 * s2 * s2))
            .clamp(0.0, 1.0);

    canvas.save();
    canvas.clipRect(bounds);

    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;

    for (var i = 0; i < ringCount; i++) {
      final indexFraction = (i + 1) / ringCount;
      final baseRadius = outerLimit * (0.28 + 0.60 * indexFraction);
      final expansion =
          outerLimit * (0.10 * (1.0 - indexFraction * 0.35)) * beatEnvelope;
      final radius = baseRadius + expansion;
      final ringAlpha =
          (baseOpacity *
                  intensity *
                  (0.45 + 0.55 * beatEnvelope) *
                  (1.0 - i * 0.16))
              .clamp(0.0, 0.55);
      if (ringAlpha <= 0.002) {
        continue;
      }

      ringPaint.color = color.withValues(alpha: ringAlpha);
      if (i == ringCount - 1) {
        // Segmented outer telemetry arcs visually distinguish Style D from
        // Style A ripples while rotating seamlessly over [0, 2*pi].
        final arcRect = Rect.fromCircle(center: center, radius: radius);
        final rotation = 2.0 * math.pi * t;
        const segmentCount = 4;
        const sweep = math.pi / 4.2;
        for (var s = 0; s < segmentCount; s++) {
          final startAngle = rotation + (s * math.pi * 2.0 / segmentCount);
          canvas.drawArc(arcRect, startAngle, sweep, false, ringPaint);
        }
      } else {
        canvas.drawCircle(center, radius, ringPaint);
      }
    }

    if (showCenterAccent) {
      final dotRadius = math.max(
        2.5,
        outerLimit * (0.09 + 0.04 * beatEnvelope),
      );
      final dotAlpha = (baseOpacity * intensity * (0.75 + 0.25 * beatEnvelope))
          .clamp(0.0, 0.65);
      final dotPaint = Paint()
        ..style = PaintingStyle.fill
        ..isAntiAlias = true
        ..color = color.withValues(alpha: dotAlpha);
      canvas.drawCircle(center, dotRadius, dotPaint);
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _FitTrackHeartRateRingsPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.color != color ||
        oldDelegate.ringCount != ringCount ||
        oldDelegate.maxRadius != maxRadius ||
        oldDelegate.intensity != intensity ||
        oldDelegate.baseOpacity != baseOpacity ||
        oldDelegate.strokeWidth != strokeWidth ||
        oldDelegate.showCenterAccent != showCenterAccent ||
        oldDelegate.alignment != alignment ||
        oldDelegate.shouldPaint != shouldPaint;
  }
}
