import 'package:flutter/material.dart';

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
    canvas: Color(0xFFF7F5F0),
    base: Color(0xFFFFFEFB),
    raised: Color(0xFFF1EFEA),
    interactive: Color(0xFFF4F6FB),
    selected: Color(0xFFDCE7FF),
    disabled: Color(0xFFE9E8E4),
    disabledContent: Color(0xFF737B87),
  );

  static const dark = AppSurfaceColors(
    canvas: Color(0xFF101A2C),
    base: Color(0xFF17243A),
    raised: Color(0xFF202E47),
    interactive: Color(0xFF263550),
    selected: Color(0xFF283F72),
    disabled: Color(0xFF2A3548),
    disabledContent: Color(0xFFAAB4C3),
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
