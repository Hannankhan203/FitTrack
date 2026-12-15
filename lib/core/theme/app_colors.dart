import 'package:flutter/material.dart';

/// Brand palette and neutral surface colors for light and dark appearance.
abstract final class AppColors {
  static const Color emerald = Color(0xFF087F5B);
  static const Color emeraldDark = Color(0xFF42D3A0);
  static const Color teal = Color(0xFF087E8B);
  static const Color tealDark = Color(0xFF57D8D0);

  static const Color lightBackground = Color(0xFFF5F8F6);
  static const Color lightSurface = Color(0xFFFFFFFF);
  static const Color lightText = Color(0xFF17231F);
  static const Color lightMuted = Color(0xFF52645C);

  static const Color darkBackground = Color(0xFF101714);
  static const Color darkSurface = Color(0xFF19221E);
  static const Color darkText = Color(0xFFE5F0EA);
  static const Color darkMuted = Color(0xFFB3C5BC);
}
