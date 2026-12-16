import 'package:flutter/material.dart';

/// Canonical FitTrack visual identity palette.
///
/// Accent values are kept separate from accessible interactive colors: bright
/// blue, violet, and coral are used as accents or with dark foregrounds, while
/// [primary] is dark enough for white text and controls.
abstract final class AppColors {
  static const Color midnightNavy = Color(0xFF101A2C);
  static const Color deepNavy = Color(0xFF142033);

  static const Color electricBlue = Color(0xFF4778E8);
  static const Color primary = Color(0xFF315FC7);
  static const Color softBlue = Color(0xFFDCE7FF);
  static const Color onSoftBlue = Color(0xFF122B5A);

  static const Color violet = Color(0xFF9474DB);
  static const Color deepViolet = Color(0xFF6B4AA5);
  static const Color softViolet = Color(0xFFE9E0FA);
  static const Color onSoftViolet = Color(0xFF281552);

  static const Color coral = Color(0xFFF28B68);
  static const Color deepCoral = Color(0xFFB74727);

  static const Color ivory = Color(0xFFF7F5F0);
  static const Color paper = Color(0xFFFFFEFB);
  static const Color muted = Color(0xFF596678);
  static const Color outline = Color(0xFF7A8493);
  static const Color outlineVariant = Color(0xFFD5D9E0);

  static const Color darkBackground = midnightNavy;
  static const Color darkSurface = Color(0xFF17243A);
  static const Color darkSurfaceElevated = Color(0xFF202E47);
  static const Color darkText = Color(0xFFF3F5FA);
  static const Color darkMuted = Color(0xFFAAB4C3);
  static const Color darkOutline = Color(0xFF8995A8);
  static const Color darkOutlineVariant = Color(0xFF3D4A60);

  static const Color success = Color(0xFF16714C);
  static const Color onSuccess = Colors.white;
  static const Color successContainer = Color(0xFFD6F1E2);
  static const Color onSuccessContainer = Color(0xFF123D29);

  static const Color warning = Color(0xFF795000);
  static const Color onWarning = Colors.white;
  static const Color warningContainer = Color(0xFFFFEFC2);
  static const Color onWarningContainer = Color(0xFF3E2A00);

  static const Color info = Color(0xFF075A78);
  static const Color onInfo = Colors.white;
  static const Color infoContainer = Color(0xFFD7EFF7);
  static const Color onInfoContainer = Color(0xFF073746);

  static const Color error = Color(0xFFB3261E);
  static const Color onError = Colors.white;
  static const Color errorContainer = Color(0xFFF9DEDC);
  static const Color onErrorContainer = Color(0xFF410E0B);

  static const Color darkPrimary = Color(0xFF9AB2FF);
  static const Color darkOnPrimary = Color(0xFF14264D);
  static const Color darkPrimaryContainer = Color(0xFF283F72);
  static const Color darkOnPrimaryContainer = Color(0xFFE2E9FF);
  static const Color darkSecondary = Color(0xFFC0A9F2);
  static const Color darkOnSecondary = Color(0xFF30204F);
  static const Color darkSecondaryContainer = Color(0xFF49366E);
  static const Color darkOnSecondaryContainer = Color(0xFFEBDDFF);
  static const Color darkTertiary = Color(0xFFFFB394);
  static const Color darkOnTertiary = Color(0xFF4A1E0B);
  static const Color darkTertiaryContainer = Color(0xFF6C321D);
  static const Color darkOnTertiaryContainer = Color(0xFFFFDBCC);

  static const Color darkSuccess = Color(0xFF8FDEAA);
  static const Color darkOnSuccess = Color(0xFF11371F);
  static const Color darkSuccessContainer = Color(0xFF1F4F35);
  static const Color darkOnSuccessContainer = Color(0xFFDDF5E4);
  static const Color darkWarning = Color(0xFFFFD16A);
  static const Color darkOnWarning = Color(0xFF432F00);
  static const Color darkWarningContainer = Color(0xFF5C4100);
  static const Color darkOnWarningContainer = Color(0xFFFFF0CE);
  static const Color darkInfo = Color(0xFF83D2F4);
  static const Color darkOnInfo = Color(0xFF003548);
  static const Color darkInfoContainer = Color(0xFF16445B);
  static const Color darkOnInfoContainer = Color(0xFFE2F6FF);
  static const Color darkError = Color(0xFFF2B8B5);
  static const Color darkOnError = Color(0xFF601410);
  static const Color darkErrorContainer = Color(0xFF8C1D18);
  static const Color darkOnErrorContainer = Color(0xFFF9DEDC);
}
