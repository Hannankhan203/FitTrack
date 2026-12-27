import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:fittrack/core/motion/ambient_ticker_controller.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_brand_colors.dart';
import 'package:fittrack/core/theme/app_colors.dart';

/// Style A — Gently expanding and fading concentric energy waves.
///
/// Reuses [progress] or an enclosing [AmbientMotionScope] when supplied, and
/// otherwise hosts its own lifecycle- and reduced-motion-aware
/// [AmbientMotionHost].
class FitTrackEnergyPulse extends StatelessWidget {
  const FitTrackEnergyPulse({
    super.key,
    this.progress,
    this.color,
    this.waveCount = 3,
    this.maxRadius,
    this.intensity = FitTrackMotion.defaultAmbientIntensity,
    this.opacity,
    this.strokeWidth = 2.0,
    this.alignment = Alignment.center,
    this.size = const Size.square(120),
    this.duration = FitTrackMotion.ambientPulse,
    this.staticProgress = FitTrackMotion.reducedMotionStaticProgress,
    this.visible = true,
    this.enabled = true,
    this.isolateRepaint = true,
  }) : assert(waveCount >= 1 && waveCount <= 6),
       assert(intensity >= 0.0),
       assert(strokeWidth > 0.0),
       assert(opacity == null || (opacity >= 0.0 && opacity <= 1.0)),
       assert(staticProgress >= 0.0 && staticProgress <= 1.0);

  /// Optional shared animation progress in `[0.0, 1.0]`.
  final Animation<double>? progress;

  /// Wave accent color. Defaults to restrained theme-aware brand accent.
  final Color? color;

  /// Number of staggered waves (`1..6`).
  final int waveCount;

  /// Optional maximum wave radius in logical pixels. Defaults to half the
  /// shortest available dimension.
  final double? maxRadius;

  /// Visual intensity multiplier clamped by [FitTrackMotion.clampIntensity].
  final double intensity;

  /// Optional base peak opacity override.
  final double? opacity;

  /// Wave outline stroke width.
  final double strokeWidth;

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
    final resolvedOpacity = opacity ?? (isDark ? 0.24 : 0.16);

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
        painter: _FitTrackEnergyPulsePainter(
          progress: effectiveAnimation,
          color: resolvedColor,
          waveCount: waveCount,
          maxRadius: maxRadius,
          intensity: effectiveIntensity,
          baseOpacity: resolvedOpacity,
          strokeWidth: strokeWidth,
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
        painter: _FitTrackEnergyPulsePainter(
          progress: sharedProgress,
          color: resolvedColor,
          waveCount: waveCount,
          maxRadius: maxRadius,
          intensity: effectiveIntensity,
          baseOpacity: resolvedOpacity,
          strokeWidth: strokeWidth,
          alignment: alignment,
          shouldPaint: shouldPaint,
        ),
      ),
    );
  }
}

class _FitTrackEnergyPulsePainter extends CustomPainter {
  _FitTrackEnergyPulsePainter({
    required this.progress,
    required this.color,
    required this.waveCount,
    required this.maxRadius,
    required this.intensity,
    required this.baseOpacity,
    required this.strokeWidth,
    required this.alignment,
    required this.shouldPaint,
  }) : super(repaint: progress);

  final Animation<double> progress;
  final Color color;
  final int waveCount;
  final double? maxRadius;
  final double intensity;
  final double baseOpacity;
  final double strokeWidth;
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
    final limitRadius = math.max(1.0, maxRadius ?? (size.shortestSide * 0.48));
    final t = progress.value.clamp(0.0, 1.0);

    canvas.save();
    canvas.clipRect(bounds);

    // Subtle breathing core aura with strictly periodic sin(2*pi*t) modulation.
    final coreBreath = 0.5 + 0.5 * math.sin(2.0 * math.pi * t);
    final coreRadius = limitRadius * (0.16 + 0.06 * coreBreath);
    final corePaint = Paint()
      ..style = PaintingStyle.fill
      ..isAntiAlias = true
      ..color = color.withValues(
        alpha: (baseOpacity * intensity * (0.35 + 0.25 * coreBreath)).clamp(
          0.0,
          0.45,
        ),
      );
    canvas.drawCircle(center, coreRadius, corePaint);

    final wavePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..isAntiAlias = true;
    final washPaint = Paint()
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    for (var i = 0; i < waveCount; i++) {
      final phase = (t + i / waveCount) % 1.0;
      final eased = FitTrackMotion.entrance.transform(phase);
      final radius = limitRadius * (0.18 + 0.82 * eased);
      // Envelopes smoothly from 0 -> 1 -> 0 so wave loops without boundary jumps.
      final envelope = math.sin(math.pi * phase);
      final waveAlpha = (baseOpacity * intensity * envelope).clamp(0.0, 0.55);
      if (waveAlpha <= 0.002) {
        continue;
      }

      washPaint.color = color.withValues(alpha: waveAlpha * 0.24);
      canvas.drawCircle(center, radius, washPaint);

      wavePaint.color = color.withValues(alpha: waveAlpha);
      canvas.drawCircle(center, radius, wavePaint);
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _FitTrackEnergyPulsePainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.color != color ||
        oldDelegate.waveCount != waveCount ||
        oldDelegate.maxRadius != maxRadius ||
        oldDelegate.intensity != intensity ||
        oldDelegate.baseOpacity != baseOpacity ||
        oldDelegate.strokeWidth != strokeWidth ||
        oldDelegate.alignment != alignment ||
        oldDelegate.shouldPaint != shouldPaint;
  }
}
