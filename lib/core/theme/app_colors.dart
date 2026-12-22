import 'package:flutter/material.dart';

/// Canonical FitTrack visual identity palette.
///
/// Brand signature colors (Midnight Navy and Electric Lime) anchor the global
/// light and dark primary roles, while explicit blue data-color tokens preserve
/// existing water, activity, workout, and protein visuals without colliding
/// with Electric Lime accents.
abstract final class AppColors {
  static const Color midnightNavy = Color(0xFF101A2C);
  static const Color electricLime = Color(0xFFA3FF12);
  static const Color lightLimeAccent = Color(0xFF3E6600);
  static const Color lightLimeContainer = Color(0xFFE9F7CE);
  static const Color onLightLimeContainer = Color(0xFF264000);
  static const Color darkLimeContainer = Color(0xFF1D331B);
  static const Color onDarkLimeContainer = Color(0xFFD9FF8C);

  static const Color primary = midnightNavy;
  static const Color onPrimary = Colors.white;
  static const Color primaryContainer = lightLimeContainer;
  static const Color onPrimaryContainer = onLightLimeContainer;

  static const Color dataBlue = Color(0xFF315FC7);
  static const Color onDataBlue = Colors.white;
  static const Color dataBlueContainer = Color(0xFFE4ECFA);
  static const Color onDataBlueContainer = Color(0xFF1A2D50);

  static const Color deepViolet = Color(0xFF6B4AA5);
  static const Color softViolet = Color(0xFFE9E0FA);
  static const Color onSoftViolet = Color(0xFF281552);

  static const Color deepCoral = Color(0xFFB74727);
  static const Color softCoral = Color(0xFFFFE2D8);
  static const Color onSoftCoral = Color(0xFF4C2114);

  static const Color lightCanvas = Color(0xFFF3F6FA);
  static const Color lightSurface = Color(0xFFFFFFFF);
  static const Color lightSurfaceLow = Color(0xFFF8FAFD);
  static const Color lightSurfaceRaised = Color(0xFFEAEFF6);
  static const Color lightSurfaceHigh = Color(0xFFE3E9F2);
  static const Color lightSurfaceHighest = Color(0xFFDCE3EE);
  static const Color lightInteractive = Color(0xFFE8EEF7);
  static const Color lightDisabled = Color(0xFFE4E9F1);
  static const Color lightDisabledContent = Color(0xFF5C697D);
  static const Color muted = Color(0xFF4D5B70);
  static const Color outline = Color(0xFF68758A);
  static const Color outlineVariant = Color(0xFFCFD8E6);

  static const Color darkBackground = Color(0xFF0B1220);
  static const Color darkSurface = Color(0xFF162238);
  static const Color darkSurfaceElevated = Color(0xFF1E2E4A);
  static const Color darkInteractive = Color(0xFF243554);
  static const Color darkSurfaceHighest = Color(0xFF2B3D5E);
  static const Color darkDisabled = Color(0xFF233047);
  static const Color darkDisabledContent = Color(0xFF8C99AF);
  static const Color darkText = Color(0xFFF3F6FA);
  static const Color darkMuted = Color(0xFF9BA9BF);
  static const Color darkOutline = Color(0xFF7E8CA4);
  static const Color darkOutlineVariant = Color(0xFF2C3C59);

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

  static const Color darkPrimary = electricLime;
  static const Color darkOnPrimary = midnightNavy;
  static const Color darkPrimaryContainer = darkLimeContainer;
  static const Color darkOnPrimaryContainer = onDarkLimeContainer;

  static const Color darkDataBlue = Color(0xFF9AB2FF);
  static const Color darkOnDataBlue = Color(0xFF14264D);
  static const Color darkDataBlueContainer = Color(0xFF1D2F52);
  static const Color darkOnDataBlueContainer = Color(0xFFE6EEFF);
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

  static Color dataBlueOf(Brightness brightness) =>
      brightness == Brightness.dark ? darkDataBlue : dataBlue;

  static Color onDataBlueOf(Brightness brightness) =>
      brightness == Brightness.dark ? darkOnDataBlue : onDataBlue;

  static Color dataBlueContainerOf(Brightness brightness) =>
      brightness == Brightness.dark ? darkDataBlueContainer : dataBlueContainer;

  static Color onDataBlueContainerOf(Brightness brightness) =>
      brightness == Brightness.dark
      ? darkOnDataBlueContainer
      : onDataBlueContainer;
}
