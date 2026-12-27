import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:fittrack/core/motion/ambient_ticker_controller.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_brand_colors.dart';
import 'package:fittrack/core/theme/app_colors.dart';

/// Style C — Smooth flowing energy wave lines suggesting athletic motion.
///
/// Renders restrained sinusoidal streamlines with continuous periodic travel and
/// zero boundary discontinuities.
class FitTrackFlowingLines extends StatelessWidget {
  const FitTrackFlowingLines({
    super.key,
    this.progress,
    this.color,
    this.secondaryColor,
    this.lineCount = 3,
    this.strokeWidth = 1.75,
    this.opacity,
    this.intensity = FitTrackMotion.defaultAmbientIntensity,
    this.amplitudeFactor = 0.12,
    this.reverseDirection = false,
    this.size = const Size(240, 120),
    this.duration = FitTrackMotion.ambient,
    this.staticProgress = FitTrackMotion.reducedMotionStaticProgress,
    this.visible = true,
    this.enabled = true,
    this.isolateRepaint = true,
  }) : assert(lineCount >= 1 && lineCount <= 6),
       assert(strokeWidth > 0.0),
       assert(intensity >= 0.0),
       assert(amplitudeFactor >= 0.0 && amplitudeFactor <= 0.45),
       assert(opacity == null || (opacity >= 0.0 && opacity <= 1.0)),
       assert(staticProgress >= 0.0 && staticProgress <= 1.0);

  /// Optional shared animation progress in `[0.0, 1.0]`.
  final Animation<double>? progress;

  /// Primary streamline color. Defaults to restrained brand/data accent.
  final Color? color;

  /// Optional secondary streamline color for alternating lines.
  final Color? secondaryColor;

  /// Number of parallel flowing streamlines (`1..6`).
  final int lineCount;

  /// Stroke thickness in logical pixels.
  final double strokeWidth;

  /// Optional base opacity override.
  final double? opacity;

  /// Visual intensity multiplier clamped by [FitTrackMotion.clampIntensity].
  final double intensity;

  /// Vertical wave amplitude expressed as a fraction of widget height.
  final double amplitudeFactor;

  /// Reverses apparent horizontal flow direction when `true`.
  final bool reverseDirection;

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
    final resolvedOpacity = opacity ?? (isDark ? 0.18 : 0.12);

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
        painter: _FitTrackFlowingLinesPainter(
          progress: effectiveAnimation,
          primaryColor: primary,
          secondaryColor: secondary,
          lineCount: lineCount,
          strokeWidth: strokeWidth,
          baseOpacity: resolvedOpacity,
          intensity: effectiveIntensity,
          amplitudeFactor: amplitudeFactor,
          reverseDirection: reverseDirection,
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
        painter: _FitTrackFlowingLinesPainter(
          progress: sharedProgress,
          primaryColor: primary,
          secondaryColor: secondary,
          lineCount: lineCount,
          strokeWidth: strokeWidth,
          baseOpacity: resolvedOpacity,
          intensity: effectiveIntensity,
          amplitudeFactor: amplitudeFactor,
          reverseDirection: reverseDirection,
          shouldPaint: shouldPaint,
        ),
      ),
    );
  }
}

class _FitTrackFlowingLinesPainter extends CustomPainter {
  _FitTrackFlowingLinesPainter({
    required this.progress,
    required this.primaryColor,
    required this.secondaryColor,
    required this.lineCount,
    required this.strokeWidth,
    required this.baseOpacity,
    required this.intensity,
    required this.amplitudeFactor,
    required this.reverseDirection,
    required this.shouldPaint,
  }) : super(repaint: progress);

  final Animation<double> progress;
  final Color primaryColor;
  final Color secondaryColor;
  final int lineCount;
  final double strokeWidth;
  final double baseOpacity;
  final double intensity;
  final double amplitudeFactor;
  final bool reverseDirection;
  final bool shouldPaint;

  static const int _sampleSegments = 20;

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
    final direction = reverseDirection ? 1.0 : -1.0;
    final amplitude = size.height * amplitudeFactor;
    final path = Path();
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;

    canvas.save();
    canvas.clipRect(bounds);

    for (var i = 0; i < lineCount; i++) {
      final verticalFraction = (i + 1) / (lineCount + 1);
      final baseY = size.height * verticalFraction;
      final phaseOffset = i * 0.68;
      final frequency = 1.25 + i * 0.22;
      final lineOpacity = (baseOpacity * intensity * (1.0 - i * 0.14)).clamp(
        0.0,
        0.42,
      );
      if (lineOpacity <= 0.002) {
        continue;
      }

      path.reset();
      for (var step = 0; step <= _sampleSegments; step++) {
        final u = step / _sampleSegments;
        final x = u * size.width;
        // Integer multiplier on t ensures exact shape match at t = 0.0 and 1.0.
        final waveTheta =
            2.0 * math.pi * (u * frequency + t * direction) + phaseOffset;
        final y = baseY + amplitude * math.sin(waveTheta);
        if (step == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }

      paint.color = (i.isEven ? primaryColor : secondaryColor).withValues(
        alpha: lineOpacity,
      );
      canvas.drawPath(path, paint);
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _FitTrackFlowingLinesPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.primaryColor != primaryColor ||
        oldDelegate.secondaryColor != secondaryColor ||
        oldDelegate.lineCount != lineCount ||
        oldDelegate.strokeWidth != strokeWidth ||
        oldDelegate.baseOpacity != baseOpacity ||
        oldDelegate.intensity != intensity ||
        oldDelegate.amplitudeFactor != amplitudeFactor ||
        oldDelegate.reverseDirection != reverseDirection ||
        oldDelegate.shouldPaint != shouldPaint;
  }
}
