import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:fittrack/core/motion/ambient_ticker_controller.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';
import 'package:fittrack/core/theme/app_brand_colors.dart';
import 'package:fittrack/core/theme/app_colors.dart';

/// Style E — Slowly drifting, low-contrast atmospheric gradient backdrop.
///
/// Uses periodic circular alignment sweep (`2 * pi * t`) so loop boundaries
/// remain completely continuous while preserving high foreground readability.
class FitTrackAnimatedGradient extends StatelessWidget {
  const FitTrackAnimatedGradient({
    super.key,
    this.progress,
    this.colors,
    this.opacity,
    this.intensity = FitTrackMotion.defaultAmbientIntensity,
    this.direction = const Offset(1.0, 0.7),
    this.borderRadius,
    this.size = const Size(240, 140),
    this.duration = FitTrackMotion.ambientDrift,
    this.staticProgress = FitTrackMotion.reducedMotionStaticProgress,
    this.visible = true,
    this.enabled = true,
    this.isolateRepaint = true,
    this.child,
  }) : assert(colors == null || colors.length >= 2),
       assert(intensity >= 0.0),
       assert(opacity == null || (opacity >= 0.0 && opacity <= 1.0)),
       assert(staticProgress >= 0.0 && staticProgress <= 1.0);

  /// Optional shared animation progress in `[0.0, 1.0]`.
  final Animation<double>? progress;

  /// Optional gradient color list (at least two colors). Defaults to subtle
  /// theme-aware Midnight Navy / Data Blue / Electric Lime wash accents.
  final List<Color>? colors;

  /// Optional base opacity override.
  final double? opacity;

  /// Visual intensity multiplier clamped by [FitTrackMotion.clampIntensity].
  final double intensity;

  /// Directional vector weighting horizontal vs vertical gradient sweep.
  final Offset direction;

  /// Optional clip radius applied around the painted gradient.
  final BorderRadiusGeometry? borderRadius;

  /// Preferred size when [child] is null and constraints are loose.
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

  /// Optional foreground widget layered above the gradient.
  final Widget? child;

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
    final resolvedOpacity = opacity ?? (isDark ? 0.22 : 0.14);
    final resolvedColors = _resolveColors(
      context: context,
      isDark: isDark,
      effectiveIntensity: effectiveIntensity,
      baseOpacity: resolvedOpacity,
    );

    Widget buildPaint(Animation<double> anim) {
      final painted = CustomPaint(
        size: child == null ? size : Size.zero,
        painter: _FitTrackAnimatedGradientPainter(
          progress: anim,
          colors: resolvedColors,
          direction: direction,
          shouldPaint: shouldPaint,
        ),
        child: child,
      );
      if (borderRadius == null) {
        return painted;
      }
      return ClipRRect(borderRadius: borderRadius!, child: painted);
    }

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
      final paintLayer = buildPaint(effectiveAnimation);
      if (!isolateRepaint) {
        return paintLayer;
      }
      return RepaintBoundary(child: paintLayer);
    }

    return AmbientMotionHost(
      visible: visible,
      enabled: enabled,
      duration: duration,
      staticProgress: staticProgress,
      isolateRepaint: isolateRepaint,
      builder: (context, sharedProgress) => buildPaint(sharedProgress),
    );
  }

  List<Color> _resolveColors({
    required BuildContext context,
    required bool isDark,
    required double effectiveIntensity,
    required double baseOpacity,
  }) {
    final scale = (baseOpacity * effectiveIntensity).clamp(0.0, 1.0);
    if (colors != null) {
      return [
        for (final color in colors!)
          color.withValues(alpha: (color.a * scale).clamp(0.0, 1.0)),
      ];
    }

    if (isDark) {
      final lime = context.brandColors.electricLime;
      return [
        AppColors.midnightNavy.withValues(
          alpha: (scale * 0.90).clamp(0.0, 0.45),
        ),
        AppColors.darkSurfaceElevated.withValues(
          alpha: (scale * 0.70).clamp(0.0, 0.35),
        ),
        lime.withValues(alpha: (scale * 0.38).clamp(0.0, 0.14)),
      ];
    }

    return [
      AppColors.lightSurfaceRaised.withValues(
        alpha: (scale * 0.85).clamp(0.0, 0.35),
      ),
      AppColors.dataBlue.withValues(alpha: (scale * 0.42).clamp(0.0, 0.14)),
      AppColors.lightLimeAccent.withValues(
        alpha: (scale * 0.30).clamp(0.0, 0.10),
      ),
    ];
  }
}

class _FitTrackAnimatedGradientPainter extends CustomPainter {
  _FitTrackAnimatedGradientPainter({
    required this.progress,
    required this.colors,
    required this.direction,
    required this.shouldPaint,
  }) : super(repaint: progress);

  final Animation<double> progress;
  final List<Color> colors;
  final Offset direction;
  final bool shouldPaint;

  @override
  void paint(Canvas canvas, Size size) {
    if (!shouldPaint || size.isEmpty || colors.length < 2) {
      return;
    }

    final bounds = Offset.zero & size;
    final t = progress.value.clamp(0.0, 1.0);
    final angle = 2.0 * math.pi * t;
    final dx = math.cos(angle) * 0.90 * direction.dx;
    final dy = math.sin(angle) * 0.90 * direction.dy;
    final begin = Alignment(dx.clamp(-1.2, 1.2), dy.clamp(-1.2, 1.2));
    final end = Alignment(-begin.x, -begin.y);

    final shader = LinearGradient(
      begin: begin,
      end: end,
      colors: colors,
    ).createShader(bounds);

    final paint = Paint()
      ..shader = shader
      ..isAntiAlias = true;
    canvas.drawRect(bounds, paint);
  }

  @override
  bool shouldRepaint(covariant _FitTrackAnimatedGradientPainter oldDelegate) {
    if (oldDelegate.progress != progress ||
        oldDelegate.direction != direction ||
        oldDelegate.shouldPaint != shouldPaint ||
        oldDelegate.colors.length != colors.length) {
      return true;
    }
    for (var i = 0; i < colors.length; i++) {
      if (oldDelegate.colors[i] != colors[i]) {
        return true;
      }
    }
    return false;
  }
}
