import 'package:flutter/material.dart';

import 'package:fittrack/core/motion/ambient_ticker_controller.dart';
import 'package:fittrack/core/motion/fit_track_motion.dart';

import 'fit_track_animated_gradient.dart';
import 'fit_track_energy_pulse.dart';
import 'fit_track_floating_particles.dart';
import 'fit_track_flowing_lines.dart';
import 'fit_track_heart_rate_rings.dart';

/// Supported decorative ambient animation styles for [FitTrackAmbientBackdrop].
enum FitTrackAmbientStyle {
  energyPulse,
  floatingParticles,
  flowingLines,
  heartRateRings,
  animatedGradient,
}

/// Lightweight ambient composition wrapper layering optional static and
/// animated decorative styles behind foreground [child] content.
///
/// Selects zero, one, or two styles explicitly via [primaryStyle] and
/// [secondaryStyle], shares a single animation progress across active layers,
/// blocks pointer interception with [IgnorePointer], excludes decorative layers
/// from accessibility semantics, and clips cleanly to bounds.
class FitTrackAmbientBackdrop extends StatelessWidget {
  const FitTrackAmbientBackdrop({
    super.key,
    required this.child,
    this.primaryStyle,
    this.secondaryStyle,
    this.progress,
    this.accentColor,
    this.secondaryAccentColor,
    this.gradientColors,
    this.intensity = FitTrackMotion.subtleAmbientIntensity,
    this.opacity,
    this.duration = FitTrackMotion.ambient,
    this.staticProgress = FitTrackMotion.reducedMotionStaticProgress,
    this.visible = true,
    this.enabled = true,
    this.staticBackgroundColor,
    this.staticBackgroundDecoration,
    this.borderRadius,
    this.clipBehavior = Clip.antiAlias,
    this.padding,
  }) : assert(intensity >= 0.0),
       assert(opacity == null || (opacity >= 0.0 && opacity <= 1.0)),
       assert(staticProgress >= 0.0 && staticProgress <= 1.0);

  /// Foreground content placed above all decorative layers.
  final Widget child;

  /// Optional primary ambient animation style. Defaults to `null`.
  final FitTrackAmbientStyle? primaryStyle;

  /// Optional secondary ambient animation style. Defaults to `null`.
  final FitTrackAmbientStyle? secondaryStyle;

  /// Optional external shared animation progress.
  final Animation<double>? progress;

  /// Primary accent color passed to active motion layers.
  final Color? accentColor;

  /// Secondary accent color passed to supporting elements.
  final Color? secondaryAccentColor;

  /// Optional gradient colors used when [FitTrackAmbientStyle.animatedGradient]
  /// is active.
  final List<Color>? gradientColors;

  /// Visual intensity multiplier clamped by [FitTrackMotion.clampIntensity].
  final double intensity;

  /// Optional peak opacity override applied to active motion layers.
  final double? opacity;

  /// Cycle duration used when creating a shared internal [AmbientMotionHost].
  final Duration duration;

  /// Static progress rendered when reduced motion is active.
  final double staticProgress;

  /// Visibility gate for offscreen or inactive surfaces.
  final bool visible;

  /// Explicit enablement gate.
  final bool enabled;

  /// Optional flat background color rendered behind animated layers.
  final Color? staticBackgroundColor;

  /// Optional static background decoration rendered behind animated layers.
  final Decoration? staticBackgroundDecoration;

  /// Optional clip corner radius around the backdrop bounds.
  final BorderRadiusGeometry? borderRadius;

  /// Clip mode applied to the backdrop bounds.
  final Clip clipBehavior;

  /// Optional inner padding applied only to [child].
  final EdgeInsetsGeometry? padding;

  bool get _hasStyles => primaryStyle != null || secondaryStyle != null;

  @override
  Widget build(BuildContext context) {
    final foreground = padding == null
        ? child
        : Padding(padding: padding!, child: child);

    final staticDecoration =
        staticBackgroundDecoration ??
        (staticBackgroundColor == null
            ? null
            : BoxDecoration(color: staticBackgroundColor));

    final Widget? motionLayer = _hasStyles
        ? Positioned.fill(
            child: IgnorePointer(
              child: ExcludeSemantics(child: _buildMotionLayer(context)),
            ),
          )
        : null;

    final Widget composed = Stack(
      fit: StackFit.passthrough,
      children: [
        if (staticDecoration != null)
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(decoration: staticDecoration),
            ),
          ),
        ?motionLayer,
        foreground,
      ],
    );

    if (clipBehavior == Clip.none) {
      return composed;
    }
    if (borderRadius != null) {
      return ClipRRect(
        borderRadius: borderRadius!,
        clipBehavior: clipBehavior,
        child: composed,
      );
    }
    return ClipRect(clipBehavior: clipBehavior, child: composed);
  }

  Widget _buildMotionLayer(BuildContext context) {
    final externalProgress =
        progress ?? AmbientMotionScope.maybeProgressOf(context);
    if (externalProgress != null) {
      return RepaintBoundary(child: _buildStyleStack(externalProgress));
    }

    return AmbientMotionHost(
      visible: visible,
      enabled: enabled,
      duration: duration,
      staticProgress: staticProgress,
      builder: (context, sharedProgress) => _buildStyleStack(sharedProgress),
    );
  }

  Widget _buildStyleStack(Animation<double> sharedProgress) {
    final layers = <Widget>[
      if (primaryStyle != null)
        _buildStyleWidget(primaryStyle!, sharedProgress),
      if (secondaryStyle != null && secondaryStyle != primaryStyle)
        _buildStyleWidget(secondaryStyle!, sharedProgress),
    ];

    if (layers.length == 1) {
      return layers.first;
    }

    return Stack(fit: StackFit.expand, children: layers);
  }

  Widget _buildStyleWidget(
    FitTrackAmbientStyle style,
    Animation<double> sharedProgress,
  ) {
    return switch (style) {
      FitTrackAmbientStyle.energyPulse => FitTrackEnergyPulse(
        progress: sharedProgress,
        color: accentColor,
        intensity: intensity,
        opacity: opacity,
        size: Size.zero,
        staticProgress: staticProgress,
        visible: visible,
        enabled: enabled,
        isolateRepaint: false,
      ),
      FitTrackAmbientStyle.floatingParticles => FitTrackFloatingParticles(
        progress: sharedProgress,
        color: accentColor,
        secondaryColor: secondaryAccentColor,
        intensity: intensity,
        opacity: opacity,
        size: Size.zero,
        staticProgress: staticProgress,
        visible: visible,
        enabled: enabled,
        isolateRepaint: false,
      ),
      FitTrackAmbientStyle.flowingLines => FitTrackFlowingLines(
        progress: sharedProgress,
        color: accentColor,
        secondaryColor: secondaryAccentColor,
        intensity: intensity,
        opacity: opacity,
        size: Size.zero,
        staticProgress: staticProgress,
        visible: visible,
        enabled: enabled,
        isolateRepaint: false,
      ),
      FitTrackAmbientStyle.heartRateRings => FitTrackHeartRateRings(
        progress: sharedProgress,
        color: accentColor,
        intensity: intensity,
        opacity: opacity,
        size: Size.zero,
        staticProgress: staticProgress,
        visible: visible,
        enabled: enabled,
        isolateRepaint: false,
      ),
      FitTrackAmbientStyle.animatedGradient => FitTrackAnimatedGradient(
        progress: sharedProgress,
        colors: gradientColors,
        intensity: intensity,
        opacity: opacity,
        size: Size.zero,
        staticProgress: staticProgress,
        visible: visible,
        enabled: enabled,
        isolateRepaint: false,
      ),
    };
  }
}
