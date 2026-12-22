import 'package:flutter/widgets.dart';

/// Centralized motion design tokens and accessibility helpers for FitTrack.
///
/// Defines canonical durations, easing curves, ambient defaults, and
/// reduced-motion resolution so upcoming visual animations share one cohesive,
/// battery-conscious timing language.
abstract final class FitTrackMotion {
  /// Instant micro-interaction duration for press states and icon nudges.
  static const Duration micro = Duration(milliseconds: 120);

  /// Crisp transition duration for toggles, chips, and compact feedback.
  static const Duration fast = Duration(milliseconds: 180);

  /// Standard duration for card, panel, and section transitions.
  static const Duration normal = Duration(milliseconds: 260);

  /// Deliberate duration for hero summaries, charts, and screen entrances.
  static const Duration slow = Duration(milliseconds: 420);

  /// Default calm cycle duration for continuous ambient background accents.
  static const Duration ambient = Duration(seconds: 10);

  /// Rhythmic pulse cycle duration for subtle live goal or workout indicators.
  static const Duration ambientPulse = Duration(milliseconds: 3200);

  /// Slow drift cycle duration for atmospheric gradients and ambient fields.
  static const Duration ambientDrift = Duration(seconds: 14);

  /// Effective transition duration when reduced motion is active.
  static const Duration reducedMotionDuration = Duration.zero;

  /// Smooth symmetric curve for standard property and state changes.
  static const Curve standard = Curves.easeInOutCubic;

  /// Decelerating curve for incoming surfaces and revealed content.
  static const Curve entrance = Curves.easeOutCubic;

  /// Accelerating curve for departing or collapsing elements.
  static const Curve exit = Curves.easeInCubic;

  /// Soft sinusoidal curve for seamless periodic ambient motion.
  static const Curve ambientCurve = Curves.easeInOutSine;

  /// Expressive deceleration curve for milestone and hero emphasis transitions.
  static const Curve emphasized = Curves.easeOutQuart;

  /// Linear progression curve for trigonometric painters and multi-phase cycles.
  static const Curve linear = Curves.linear;

  /// Minimum supported ambient visual intensity multiplier.
  static const double minAmbientIntensity = 0.0;

  /// Subtle ambient intensity multiplier for dense or data-heavy surfaces.
  static const double subtleAmbientIntensity = 0.65;

  /// Default ambient intensity multiplier for balanced visual presence.
  static const double defaultAmbientIntensity = 1.0;

  /// Maximum supported ambient visual intensity multiplier.
  static const double maxAmbientIntensity = 1.5;

  /// Minimum supported ambient speed multiplier.
  static const double minAmbientSpeed = 0.25;

  /// Calm ambient speed multiplier for low-distraction screens.
  static const double calmAmbientSpeed = 0.8;

  /// Default ambient speed multiplier.
  static const double defaultAmbientSpeed = 1.0;

  /// Energetic ambient speed multiplier for active workout contexts.
  static const double energeticAmbientSpeed = 1.25;

  /// Maximum supported ambient speed multiplier.
  static const double maxAmbientSpeed = 2.5;

  /// Stable composed progress value rendered when continuous ambient motion is
  /// paused due to reduced-motion preferences.
  static const double reducedMotionStaticProgress = 0.25;

  /// Returns whether reduced motion is active for [context].
  ///
  /// Uses [FitTrackMotionScope] when an explicit override is provided; otherwise
  /// falls back to `MediaQuery.disableAnimationsOf(context)`.
  static bool isReducedMotion(BuildContext context) {
    final override = FitTrackMotionScope.maybeOf(context)?.reducedMotion;
    if (override != null) {
      return override;
    }
    return MediaQuery.disableAnimationsOf(context);
  }

  /// Resolves [duration] to [reducedMotionDuration] when reduced motion is
  /// active for [context].
  static Duration effectiveDuration(BuildContext context, Duration duration) {
    if (isReducedMotion(context)) {
      return reducedMotionDuration;
    }
    return duration;
  }

  /// Scales an ambient cycle [baseDuration] inversely by [speed].
  static Duration scaledAmbientDuration(
    Duration baseDuration, {
    double speed = defaultAmbientSpeed,
  }) {
    if (baseDuration <= Duration.zero) {
      return Duration.zero;
    }
    final clampedSpeed = clampSpeed(speed);
    final scaledMicros = (baseDuration.inMicroseconds / clampedSpeed)
        .round()
        .clamp(1, baseDuration.inMicroseconds * 10);
    return Duration(microseconds: scaledMicros);
  }

  /// Resolves the effective ambient cycle duration for [context], incorporating
  /// any speed multiplier configured on an enclosing [FitTrackMotionScope].
  static Duration resolveAmbientDuration(
    BuildContext context, {
    Duration baseDuration = ambient,
    double speed = defaultAmbientSpeed,
  }) {
    final scopeSpeed =
        FitTrackMotionScope.maybeOf(context)?.ambientSpeed ??
        defaultAmbientSpeed;
    return scaledAmbientDuration(baseDuration, speed: speed * scopeSpeed);
  }

  /// Clamps an ambient visual intensity value into the supported range.
  static double clampIntensity(double intensity) {
    return intensity.clamp(minAmbientIntensity, maxAmbientIntensity).toDouble();
  }

  /// Clamps an ambient speed multiplier into the supported range.
  static double clampSpeed(double speed) {
    return speed.clamp(minAmbientSpeed, maxAmbientSpeed).toDouble();
  }

  /// Clamps static progress into `[0.0, 1.0]`.
  static double clampStaticProgress(double progress) {
    return progress.clamp(0.0, 1.0).toDouble();
  }

  /// Resolves the effective ambient visual intensity for [context].
  ///
  /// Returns `0.0` when disabled, invisible, or reduced motion is active.
  static double effectiveAmbientIntensity(
    BuildContext context, {
    double intensity = defaultAmbientIntensity,
    bool visible = true,
    bool enabled = true,
  }) {
    final config = FitTrackMotionScope.maybeOf(context);
    final scopeEnabled = config?.ambientEnabled ?? true;
    if (!visible || !enabled || !scopeEnabled || isReducedMotion(context)) {
      return 0.0;
    }
    final scopeIntensity = config?.ambientIntensity ?? defaultAmbientIntensity;
    return clampIntensity(intensity * scopeIntensity);
  }

  /// Returns whether continuous ambient motion should currently run for
  /// [context] given explicit [visible] and [enabled] gates, `TickerMode`,
  /// `FitTrackMotionScope`, and reduced-motion preferences.
  static bool shouldAnimateAmbient(
    BuildContext context, {
    bool visible = true,
    bool enabled = true,
  }) {
    if (!visible || !enabled) {
      return false;
    }
    final scopeEnabled =
        FitTrackMotionScope.maybeOf(context)?.ambientEnabled ?? true;
    if (!scopeEnabled) {
      return false;
    }
    if (!TickerMode.valuesOf(context).enabled) {
      return false;
    }
    return !isReducedMotion(context);
  }
}

/// Immutable subtree motion configuration for [FitTrackMotionScope].
@immutable
class FitTrackMotionConfig {
  const FitTrackMotionConfig({
    this.reducedMotion,
    this.ambientEnabled = true,
    this.ambientIntensity = FitTrackMotion.defaultAmbientIntensity,
    this.ambientSpeed = FitTrackMotion.defaultAmbientSpeed,
  });

  /// Explicit override for reduced-motion behavior.
  ///
  /// When `null`, [FitTrackMotion.isReducedMotion] defers to
  /// `MediaQuery.disableAnimationsOf(context)`.
  final bool? reducedMotion;

  /// Whether ambient background animations are allowed in this subtree.
  final bool ambientEnabled;

  /// Multiplier applied to ambient visual intensity tokens.
  final double ambientIntensity;

  /// Multiplier applied to ambient cycle speed.
  final double ambientSpeed;

  /// Returns an updated copy of this motion configuration.
  FitTrackMotionConfig copyWith({
    bool? reducedMotion,
    bool clearReducedMotion = false,
    bool? ambientEnabled,
    double? ambientIntensity,
    double? ambientSpeed,
  }) {
    return FitTrackMotionConfig(
      reducedMotion: clearReducedMotion
          ? null
          : (reducedMotion ?? this.reducedMotion),
      ambientEnabled: ambientEnabled ?? this.ambientEnabled,
      ambientIntensity: ambientIntensity ?? this.ambientIntensity,
      ambientSpeed: ambientSpeed ?? this.ambientSpeed,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is FitTrackMotionConfig &&
        other.reducedMotion == reducedMotion &&
        other.ambientEnabled == ambientEnabled &&
        other.ambientIntensity == ambientIntensity &&
        other.ambientSpeed == ambientSpeed;
  }

  @override
  int get hashCode => Object.hash(
    reducedMotion,
    ambientEnabled,
    ambientIntensity,
    ambientSpeed,
  );
}

/// Propagates [FitTrackMotionConfig] overrides to descendant widgets.
class FitTrackMotionScope extends InheritedWidget {
  const FitTrackMotionScope({
    super.key,
    required this.config,
    required super.child,
  });

  /// Motion preferences for descendants in this subtree.
  final FitTrackMotionConfig config;

  /// Returns the nearest [FitTrackMotionConfig], or `null` if none exists.
  static FitTrackMotionConfig? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<FitTrackMotionScope>()
        ?.config;
  }

  /// Returns the nearest [FitTrackMotionConfig] or default configuration.
  static FitTrackMotionConfig of(BuildContext context) {
    return maybeOf(context) ?? const FitTrackMotionConfig();
  }

  @override
  bool updateShouldNotify(FitTrackMotionScope oldWidget) {
    return config != oldWidget.config;
  }
}
