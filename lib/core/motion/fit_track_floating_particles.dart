import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:fittrack/core/motion/ambient_ticker_controller.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_brand_colors.dart';
import 'package:fittrack/core/theme/app_colors.dart';

/// Style B — Lightweight, deterministic floating particles with subtle drift.
///
/// Uses a precomputed seed table so zero random number generation or seed
/// allocations occur during painting.
class FitTrackFloatingParticles extends StatelessWidget {
  const FitTrackFloatingParticles({
    super.key,
    this.progress,
    this.color,
    this.secondaryColor,
    this.particleCount = 10,
    this.minRadius = 1.6,
    this.maxRadius = 3.8,
    this.intensity = FitTrackMotion.defaultAmbientIntensity,
    this.opacity,
    this.size = const Size(240, 140),
    this.duration = FitTrackMotion.ambientDrift,
    this.staticProgress = FitTrackMotion.reducedMotionStaticProgress,
    this.visible = true,
    this.enabled = true,
    this.isolateRepaint = true,
  }) : assert(particleCount >= 1 && particleCount <= 24),
       assert(minRadius > 0.0 && maxRadius >= minRadius),
       assert(intensity >= 0.0),
       assert(opacity == null || (opacity >= 0.0 && opacity <= 1.0)),
       assert(staticProgress >= 0.0 && staticProgress <= 1.0);

  /// Optional shared animation progress in `[0.0, 1.0]`.
  final Animation<double>? progress;

  /// Primary particle tint. Defaults to Electric Lime on dark surfaces and
  /// Data Blue on light surfaces.
  final Color? color;

  /// Optional alternating accent tint for subtle depth.
  final Color? secondaryColor;

  /// Number of deterministic particles (`1..24`). Defaults to `10`.
  final int particleCount;

  /// Minimum particle dot radius in logical pixels.
  final double minRadius;

  /// Maximum particle dot radius in logical pixels.
  final double maxRadius;

  /// Visual intensity multiplier clamped by [FitTrackMotion.clampIntensity].
  final double intensity;

  /// Optional base peak opacity override.
  final double? opacity;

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
    final primary =
        color ??
        (isDark ? context.brandColors.electricLime : AppColors.dataBlue);
    final secondary =
        secondaryColor ??
        (isDark ? AppColors.darkDataBlue : AppColors.lightLimeAccent);
    final resolvedOpacity = opacity ?? (isDark ? 0.24 : 0.14);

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
        painter: _FitTrackFloatingParticlesPainter(
          progress: effectiveAnimation,
          primaryColor: primary,
          secondaryColor: secondary,
          particleCount: particleCount,
          minRadius: minRadius,
          maxRadius: maxRadius,
          intensity: effectiveIntensity,
          baseOpacity: resolvedOpacity,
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
        painter: _FitTrackFloatingParticlesPainter(
          progress: sharedProgress,
          primaryColor: primary,
          secondaryColor: secondary,
          particleCount: particleCount,
          minRadius: minRadius,
          maxRadius: maxRadius,
          intensity: effectiveIntensity,
          baseOpacity: resolvedOpacity,
          shouldPaint: shouldPaint,
        ),
      ),
    );
  }
}

class _ParticleSeed {
  const _ParticleSeed({
    required this.x,
    required this.y,
    required this.radiusFactor,
    required this.driftX,
    required this.driftY,
    required this.phase,
    required this.cycles,
    required this.useSecondary,
  });

  final double x;
  final double y;
  final double radiusFactor;
  final double driftX;
  final double driftY;
  final double phase;
  final int cycles;
  final bool useSecondary;
}

class _FitTrackFloatingParticlesPainter extends CustomPainter {
  _FitTrackFloatingParticlesPainter({
    required this.progress,
    required this.primaryColor,
    required this.secondaryColor,
    required this.particleCount,
    required this.minRadius,
    required this.maxRadius,
    required this.intensity,
    required this.baseOpacity,
    required this.shouldPaint,
  }) : super(repaint: progress);

  final Animation<double> progress;
  final Color primaryColor;
  final Color secondaryColor;
  final int particleCount;
  final double minRadius;
  final double maxRadius;
  final double intensity;
  final double baseOpacity;
  final bool shouldPaint;

  // Deterministic seed table avoids per-frame RNG allocations and preserves
  // low visual density even at maximum count.
  static const List<_ParticleSeed> _seeds = [
    _ParticleSeed(
      x: 0.12,
      y: 0.22,
      radiusFactor: 0.35,
      driftX: 0.030,
      driftY: 0.045,
      phase: 0.05,
      cycles: 1,
      useSecondary: false,
    ),
    _ParticleSeed(
      x: 0.84,
      y: 0.18,
      radiusFactor: 0.65,
      driftX: 0.025,
      driftY: 0.040,
      phase: 0.21,
      cycles: 1,
      useSecondary: true,
    ),
    _ParticleSeed(
      x: 0.34,
      y: 0.72,
      radiusFactor: 0.85,
      driftX: 0.022,
      driftY: 0.038,
      phase: 0.42,
      cycles: 1,
      useSecondary: false,
    ),
    _ParticleSeed(
      x: 0.67,
      y: 0.62,
      radiusFactor: 0.45,
      driftX: 0.035,
      driftY: 0.032,
      phase: 0.63,
      cycles: 2,
      useSecondary: true,
    ),
    _ParticleSeed(
      x: 0.20,
      y: 0.50,
      radiusFactor: 0.55,
      driftX: 0.028,
      driftY: 0.050,
      phase: 0.79,
      cycles: 1,
      useSecondary: true,
    ),
    _ParticleSeed(
      x: 0.90,
      y: 0.76,
      radiusFactor: 0.75,
      driftX: 0.020,
      driftY: 0.042,
      phase: 0.14,
      cycles: 1,
      useSecondary: false,
    ),
    _ParticleSeed(
      x: 0.51,
      y: 0.28,
      radiusFactor: 0.30,
      driftX: 0.032,
      driftY: 0.036,
      phase: 0.36,
      cycles: 2,
      useSecondary: false,
    ),
    _ParticleSeed(
      x: 0.74,
      y: 0.38,
      radiusFactor: 0.90,
      driftX: 0.026,
      driftY: 0.046,
      phase: 0.55,
      cycles: 1,
      useSecondary: true,
    ),
    _ParticleSeed(
      x: 0.43,
      y: 0.86,
      radiusFactor: 0.50,
      driftX: 0.024,
      driftY: 0.030,
      phase: 0.88,
      cycles: 1,
      useSecondary: false,
    ),
    _ParticleSeed(
      x: 0.10,
      y: 0.84,
      radiusFactor: 0.70,
      driftX: 0.029,
      driftY: 0.035,
      phase: 0.72,
      cycles: 2,
      useSecondary: true,
    ),
    _ParticleSeed(
      x: 0.59,
      y: 0.14,
      radiusFactor: 0.40,
      driftX: 0.021,
      driftY: 0.044,
      phase: 0.29,
      cycles: 1,
      useSecondary: true,
    ),
    _ParticleSeed(
      x: 0.27,
      y: 0.15,
      radiusFactor: 0.60,
      driftX: 0.033,
      driftY: 0.034,
      phase: 0.93,
      cycles: 1,
      useSecondary: false,
    ),
    _ParticleSeed(
      x: 0.80,
      y: 0.54,
      radiusFactor: 0.25,
      driftX: 0.026,
      driftY: 0.039,
      phase: 0.47,
      cycles: 2,
      useSecondary: false,
    ),
    _ParticleSeed(
      x: 0.48,
      y: 0.52,
      radiusFactor: 0.80,
      driftX: 0.018,
      driftY: 0.041,
      phase: 0.68,
      cycles: 1,
      useSecondary: true,
    ),
    _ParticleSeed(
      x: 0.63,
      y: 0.83,
      radiusFactor: 0.55,
      driftX: 0.030,
      driftY: 0.028,
      phase: 0.11,
      cycles: 1,
      useSecondary: false,
    ),
    _ParticleSeed(
      x: 0.16,
      y: 0.36,
      radiusFactor: 0.95,
      driftX: 0.022,
      driftY: 0.037,
      phase: 0.59,
      cycles: 1,
      useSecondary: true,
    ),
    _ParticleSeed(
      x: 0.93,
      y: 0.42,
      radiusFactor: 0.35,
      driftX: 0.024,
      driftY: 0.048,
      phase: 0.84,
      cycles: 2,
      useSecondary: false,
    ),
    _ParticleSeed(
      x: 0.38,
      y: 0.38,
      radiusFactor: 0.62,
      driftX: 0.027,
      driftY: 0.033,
      phase: 0.19,
      cycles: 1,
      useSecondary: true,
    ),
    _ParticleSeed(
      x: 0.72,
      y: 0.12,
      radiusFactor: 0.48,
      driftX: 0.023,
      driftY: 0.043,
      phase: 0.76,
      cycles: 1,
      useSecondary: false,
    ),
    _ParticleSeed(
      x: 0.06,
      y: 0.64,
      radiusFactor: 0.72,
      driftX: 0.020,
      driftY: 0.031,
      phase: 0.33,
      cycles: 2,
      useSecondary: true,
    ),
    _ParticleSeed(
      x: 0.54,
      y: 0.69,
      radiusFactor: 0.28,
      driftX: 0.031,
      driftY: 0.036,
      phase: 0.91,
      cycles: 1,
      useSecondary: false,
    ),
    _ParticleSeed(
      x: 0.24,
      y: 0.65,
      radiusFactor: 0.66,
      driftX: 0.025,
      driftY: 0.045,
      phase: 0.40,
      cycles: 1,
      useSecondary: true,
    ),
    _ParticleSeed(
      x: 0.86,
      y: 0.90,
      radiusFactor: 0.42,
      driftX: 0.019,
      driftY: 0.029,
      phase: 0.61,
      cycles: 1,
      useSecondary: false,
    ),
    _ParticleSeed(
      x: 0.40,
      y: 0.10,
      radiusFactor: 0.58,
      driftX: 0.028,
      driftY: 0.038,
      phase: 0.08,
      cycles: 2,
      useSecondary: true,
    ),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (!shouldPaint ||
        size.isEmpty ||
        intensity <= 0.0 ||
        baseOpacity <= 0.0) {
      return;
    }

    final bounds = Offset.zero & size;
    final t = progress.value.clamp(0.0, 1.0);
    final count = math.min(particleCount, _seeds.length);
    final paint = Paint()
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    canvas.save();
    canvas.clipRect(bounds);

    for (var i = 0; i < count; i++) {
      final seed = _seeds[i];
      // Integer cycles ensure exact periodic continuity at t = 0.0 and t = 1.0.
      final angle = 2.0 * math.pi * (t * seed.cycles + seed.phase);
      final cx = (seed.x + math.cos(angle) * seed.driftX) * size.width;
      final cy =
          (seed.y + math.sin(angle + seed.phase * math.pi) * seed.driftY) *
          size.height;
      final radius = minRadius + (maxRadius - minRadius) * seed.radiusFactor;
      final pulse = 0.45 + 0.55 * (0.5 + 0.5 * math.sin(angle + 1.1));
      final alpha = (baseOpacity * intensity * pulse).clamp(0.0, 0.48);
      if (alpha <= 0.002) {
        continue;
      }

      final baseColor = seed.useSecondary ? secondaryColor : primaryColor;
      paint.color = baseColor.withValues(alpha: alpha);
      canvas.drawCircle(Offset(cx, cy), radius, paint);
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _FitTrackFloatingParticlesPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.primaryColor != primaryColor ||
        oldDelegate.secondaryColor != secondaryColor ||
        oldDelegate.particleCount != particleCount ||
        oldDelegate.minRadius != minRadius ||
        oldDelegate.maxRadius != maxRadius ||
        oldDelegate.intensity != intensity ||
        oldDelegate.baseOpacity != baseOpacity ||
        oldDelegate.shouldPaint != shouldPaint;
  }
}
