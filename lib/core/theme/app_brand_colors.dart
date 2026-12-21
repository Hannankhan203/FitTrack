import 'package:flutter/material.dart';

import 'app_colors.dart';

/// Theme-governed FitTrack brand accent roles.
///
/// Keeps Electric Lime and Midnight Navy available across light and dark modes
/// without replacing functional interactive blue or semantic status colors.
@immutable
class AppBrandColors extends ThemeExtension<AppBrandColors> {
  const AppBrandColors({
    required this.surface,
    required this.onSurface,
    required this.electricLime,
    required this.onElectricLime,
    required this.accent,
    required this.onAccent,
    required this.accentContainer,
    required this.onAccentContainer,
  });

  /// Canonical Midnight Navy brand anchor surface.
  final Color surface;

  /// Foreground ink on [surface].
  final Color onSurface;

  /// Signature Electric Lime accent reserved for dark or [surface] backdrops.
  final Color electricLime;

  /// Foreground ink on [electricLime].
  final Color onElectricLime;

  /// Mode-appropriate accessible brand lime foreground for standard surfaces.
  final Color accent;

  /// Foreground ink on [accent].
  final Color onAccent;

  /// Mode-appropriate tinted lime container for highlight badges and callouts.
  final Color accentContainer;

  /// Foreground ink on [accentContainer].
  final Color onAccentContainer;

  static const light = AppBrandColors(
    surface: AppColors.midnightNavy,
    onSurface: Colors.white,
    electricLime: AppColors.electricLime,
    onElectricLime: AppColors.midnightNavy,
    accent: AppColors.lightLimeAccent,
    onAccent: Colors.white,
    accentContainer: AppColors.lightLimeContainer,
    onAccentContainer: AppColors.onLightLimeContainer,
  );

  static const dark = AppBrandColors(
    surface: AppColors.midnightNavy,
    onSurface: Colors.white,
    electricLime: AppColors.electricLime,
    onElectricLime: AppColors.midnightNavy,
    accent: AppColors.electricLime,
    onAccent: AppColors.midnightNavy,
    accentContainer: AppColors.darkLimeContainer,
    onAccentContainer: AppColors.onDarkLimeContainer,
  );

  @override
  AppBrandColors copyWith({
    Color? surface,
    Color? onSurface,
    Color? electricLime,
    Color? onElectricLime,
    Color? accent,
    Color? onAccent,
    Color? accentContainer,
    Color? onAccentContainer,
  }) => AppBrandColors(
    surface: surface ?? this.surface,
    onSurface: onSurface ?? this.onSurface,
    electricLime: electricLime ?? this.electricLime,
    onElectricLime: onElectricLime ?? this.onElectricLime,
    accent: accent ?? this.accent,
    onAccent: onAccent ?? this.onAccent,
    accentContainer: accentContainer ?? this.accentContainer,
    onAccentContainer: onAccentContainer ?? this.onAccentContainer,
  );

  @override
  AppBrandColors lerp(covariant AppBrandColors? other, double t) {
    if (other == null) return this;
    return AppBrandColors(
      surface: Color.lerp(surface, other.surface, t)!,
      onSurface: Color.lerp(onSurface, other.onSurface, t)!,
      electricLime: Color.lerp(electricLime, other.electricLime, t)!,
      onElectricLime: Color.lerp(onElectricLime, other.onElectricLime, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
      accentContainer: Color.lerp(accentContainer, other.accentContainer, t)!,
      onAccentContainer: Color.lerp(
        onAccentContainer,
        other.onAccentContainer,
        t,
      )!,
    );
  }
}

/// Convenient [BuildContext] access to FitTrack's [AppBrandColors] extension.
extension AppBrandColorsContext on BuildContext {
  AppBrandColors get brandColors {
    final theme = Theme.of(this);
    return theme.extension<AppBrandColors>() ??
        (theme.brightness == Brightness.dark
            ? AppBrandColors.dark
            : AppBrandColors.light);
  }
}
