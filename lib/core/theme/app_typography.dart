import 'package:flutter/material.dart';

/// Bundled FitTrack typography. Weights use the families' variable `wght` axes.
abstract final class AppTypography {
  static const String headingFamily = 'Plus Jakarta Sans';
  static const String bodyFamily = 'Inter';

  static TextTheme textTheme(Brightness brightness) {
    final foreground = brightness == Brightness.light
        ? const Color(0xFF142033)
        : const Color(0xFFF3F5FA);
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

  /// Numeric style for changing metrics, with tabular figures to avoid jitter.
  static TextStyle metricLarge(Brightness brightness) => TextStyle(
    fontFamily: bodyFamily,
    fontSize: 32,
    fontWeight: FontWeight.w700,
    height: 1.2,
    color: brightness == Brightness.light
        ? const Color(0xFF142033)
        : const Color(0xFFF3F5FA),
    fontFeatures: const [FontFeature.tabularFigures()],
  );

  /// Compact numeric style for cards and chart labels.
  static TextStyle metricMedium(Brightness brightness) => TextStyle(
    fontFamily: bodyFamily,
    fontSize: 20,
    fontWeight: FontWeight.w700,
    height: 1.25,
    color: brightness == Brightness.light
        ? const Color(0xFF142033)
        : const Color(0xFFF3F5FA),
    fontFeatures: const [FontFeature.tabularFigures()],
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
    fontSize: size,
    fontWeight: FontWeight.values[(weight ~/ 100) - 1],
    height: height,
    color: color,
  );
}
