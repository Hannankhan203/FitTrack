import 'package:flutter/material.dart';

import 'app_colors.dart';

/// Bundled FitTrack typography. Weights use the families' variable `wght` axes.
abstract final class AppTypography {
  static const String headingFamily = 'Plus Jakarta Sans';
  static const String bodyFamily = 'Inter';

  static Color _foreground(Brightness brightness) =>
      brightness == Brightness.light
      ? AppColors.midnightNavy
      : AppColors.darkText;

  static TextTheme textTheme(Brightness brightness) {
    final foreground = _foreground(brightness);
    return TextTheme(
      displayLarge: _heading(48, 700, height: 1.12, color: foreground),
      displayMedium: _heading(40, 700, height: 1.15, color: foreground),
      displaySmall: _heading(32, 700, height: 1.2, color: foreground),
      headlineLarge: _heading(28, 700, height: 1.22, color: foreground),
      headlineMedium: _heading(24, 700, height: 1.25, color: foreground),
      headlineSmall: _heading(22, 700, height: 1.28, color: foreground),
      titleLarge: _heading(20, 700, height: 1.3, color: foreground),
      titleMedium: _body(16, 600, height: 1.4, color: foreground),
      titleSmall: _body(14, 600, height: 1.4, color: foreground),
      bodyLarge: _body(16, 400, height: 1.5, color: foreground),
      bodyMedium: _body(14, 400, height: 1.5, color: foreground),
      bodySmall: _body(12, 400, height: 1.45, color: foreground),
      labelLarge: _body(14, 600, height: 1.35, color: foreground),
      labelMedium: _body(12, 600, height: 1.35, color: foreground),
      labelSmall: _body(11, 600, height: 1.35, color: foreground),
    );
  }

  /// Material 3 [TextTheme] with explicit `inherit: false` styles matching
  /// [ThemeData]'s localized typography for safe [TextStyle.lerp] transitions.
  static TextTheme resolvedTextTheme(
    Brightness brightness,
    ColorScheme colorScheme,
  ) {
    final baseTypography = Typography.material2021(colorScheme: colorScheme);
    final base = brightness == Brightness.light
        ? baseTypography.black
        : baseTypography.white;
    final merged = base.merge(textTheme(brightness));
    return TextTheme(
      displayLarge: merged.displayLarge?.copyWith(inherit: false),
      displayMedium: merged.displayMedium?.copyWith(inherit: false),
      displaySmall: merged.displaySmall?.copyWith(inherit: false),
      headlineLarge: merged.headlineLarge?.copyWith(inherit: false),
      headlineMedium: merged.headlineMedium?.copyWith(inherit: false),
      headlineSmall: merged.headlineSmall?.copyWith(inherit: false),
      titleLarge: merged.titleLarge?.copyWith(inherit: false),
      titleMedium: merged.titleMedium?.copyWith(inherit: false),
      titleSmall: merged.titleSmall?.copyWith(inherit: false),
      bodyLarge: merged.bodyLarge?.copyWith(inherit: false),
      bodyMedium: merged.bodyMedium?.copyWith(inherit: false),
      bodySmall: merged.bodySmall?.copyWith(inherit: false),
      labelLarge: merged.labelLarge?.copyWith(inherit: false),
      labelMedium: merged.labelMedium?.copyWith(inherit: false),
      labelSmall: merged.labelSmall?.copyWith(inherit: false),
    );
  }

  /// Numeric style for changing metrics, with tabular figures to avoid jitter.
  static TextStyle metricLarge(Brightness brightness) => TextStyle(
    fontFamily: bodyFamily,
    fontSize: 32,
    fontWeight: FontWeight.w700,
    height: 1.2,
    color: _foreground(brightness),
    fontFeatures: const [FontFeature.tabularFigures()],
    fontVariations: const [FontVariation('opsz', 32)],
  );

  /// Compact numeric style for cards and chart labels.
  static TextStyle metricMedium(Brightness brightness) => TextStyle(
    fontFamily: bodyFamily,
    fontSize: 20,
    fontWeight: FontWeight.w700,
    height: 1.25,
    color: _foreground(brightness),
    fontFeatures: const [FontFeature.tabularFigures()],
    fontVariations: const [FontVariation('opsz', 20)],
  );

  /// Card-size values that preserve the existing 16 px visual hierarchy.
  static TextStyle metricCompact(Brightness brightness) => TextStyle(
    fontFamily: bodyFamily,
    fontSize: 16,
    fontWeight: FontWeight.w700,
    height: 1.35,
    color: _foreground(brightness),
    fontFeatures: const [FontFeature.tabularFigures()],
    fontVariations: const [FontVariation('opsz', 16)],
  );

  /// Dense metadata values remain 14 px while using tabular number forms.
  static TextStyle metricSmall(Brightness brightness) => TextStyle(
    fontFamily: bodyFamily,
    fontSize: 14,
    fontWeight: FontWeight.w700,
    height: 1.35,
    color: _foreground(brightness),
    fontFeatures: const [FontFeature.tabularFigures()],
    fontVariations: const [FontVariation('opsz', 14)],
  );

  /// Theme-colored Inter style for chart labels drawn outside widget layout.
  static TextStyle chartLabel({
    required Color color,
    required double fontSize,
  }) => TextStyle(
    fontFamily: bodyFamily,
    fontSize: fontSize,
    fontWeight: FontWeight.w400,
    height: 1.25,
    color: color,
    fontVariations: [FontVariation('opsz', fontSize.clamp(14, 32).toDouble())],
  );

  static TextStyle _heading(
    double size,
    int weight, {
    required double height,
    required Color color,
  }) => TextStyle(
    fontFamily: headingFamily,
    fontSize: size,
    fontWeight: FontWeight.values[(weight ~/ 100) - 1],
    height: height,
    color: color,
  );

  static TextStyle _body(
    double size,
    int weight, {
    required double height,
    required Color color,
  }) => TextStyle(
    fontFamily: bodyFamily,
    fontVariations: [FontVariation('opsz', size.clamp(14, 32).toDouble())],
    fontSize: size,
    fontWeight: FontWeight.values[(weight ~/ 100) - 1],
    height: height,
    color: color,
  );
}
