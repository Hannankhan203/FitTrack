import 'package:flutter/material.dart';

import 'app_colors.dart';

/// App-specific surface roles for cards and future feature-level compositions.
@immutable
class AppSurfaceColors extends ThemeExtension<AppSurfaceColors> {
  const AppSurfaceColors({
    required this.canvas,
    required this.base,
    required this.raised,
    required this.interactive,
    required this.selected,
    required this.disabled,
    required this.disabledContent,
  });

  final Color canvas;
  final Color base;
  final Color raised;
  final Color interactive;
  final Color selected;
  final Color disabled;
  final Color disabledContent;

  static const light = AppSurfaceColors(
    canvas: AppColors.lightCanvas,
    base: AppColors.lightSurface,
    raised: AppColors.lightSurfaceRaised,
    interactive: AppColors.lightInteractive,
    selected: AppColors.primaryContainer,
    disabled: AppColors.lightDisabled,
    disabledContent: AppColors.lightDisabledContent,
  );

  static const dark = AppSurfaceColors(
    canvas: AppColors.darkBackground,
    base: AppColors.darkSurface,
    raised: AppColors.darkSurfaceElevated,
    interactive: AppColors.darkInteractive,
    selected: AppColors.darkPrimaryContainer,
    disabled: AppColors.darkDisabled,
    disabledContent: AppColors.darkDisabledContent,
  );

  @override
  AppSurfaceColors copyWith({
    Color? canvas,
    Color? base,
    Color? raised,
    Color? interactive,
    Color? selected,
    Color? disabled,
    Color? disabledContent,
  }) => AppSurfaceColors(
    canvas: canvas ?? this.canvas,
    base: base ?? this.base,
    raised: raised ?? this.raised,
    interactive: interactive ?? this.interactive,
    selected: selected ?? this.selected,
    disabled: disabled ?? this.disabled,
    disabledContent: disabledContent ?? this.disabledContent,
  );

  @override
  AppSurfaceColors lerp(covariant AppSurfaceColors? other, double t) {
    if (other == null) return this;
    return AppSurfaceColors(
      canvas: Color.lerp(canvas, other.canvas, t)!,
      base: Color.lerp(base, other.base, t)!,
      raised: Color.lerp(raised, other.raised, t)!,
      interactive: Color.lerp(interactive, other.interactive, t)!,
      selected: Color.lerp(selected, other.selected, t)!,
      disabled: Color.lerp(disabled, other.disabled, t)!,
      disabledContent: Color.lerp(disabledContent, other.disabledContent, t)!,
    );
  }
}
