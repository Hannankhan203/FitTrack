import 'package:flutter/material.dart';

/// Semantic status colors for feedback that is not represented by the
/// Material ColorScheme (success, warning, and informational states).
@immutable
class AppSemanticColors extends ThemeExtension<AppSemanticColors> {
  const AppSemanticColors({
    required this.success,
    required this.onSuccess,
    required this.successContainer,
    required this.onSuccessContainer,
    required this.warning,
    required this.onWarning,
    required this.warningContainer,
    required this.onWarningContainer,
    required this.info,
    required this.onInfo,
    required this.infoContainer,
    required this.onInfoContainer,
  });

  final Color success;
  final Color onSuccess;
  final Color successContainer;
  final Color onSuccessContainer;
  final Color warning;
  final Color onWarning;
  final Color warningContainer;
  final Color onWarningContainer;
  final Color info;
  final Color onInfo;
  final Color infoContainer;
  final Color onInfoContainer;

  static const light = AppSemanticColors(
    success: Color(0xFF146C43),
    onSuccess: Color(0xFFFFFFFF),
    successContainer: Color(0xFFD2F4DF),
    onSuccessContainer: Color(0xFF123D27),
    warning: Color(0xFF805600),
    onWarning: Color(0xFFFFFFFF),
    warningContainer: Color(0xFFFFF0C2),
    onWarningContainer: Color(0xFF3E2B00),
    info: Color(0xFF075E8C),
    onInfo: Color(0xFFFFFFFF),
    infoContainer: Color(0xFFD6EFFB),
    onInfoContainer: Color(0xFF08364A),
  );

  static const dark = AppSemanticColors(
    success: Color(0xFF8FDEAA),
    onSuccess: Color(0xFF11371F),
    successContainer: Color(0xFF1F4F35),
    onSuccessContainer: Color(0xFFDDF5E4),
    warning: Color(0xFFFFD16A),
    onWarning: Color(0xFF432F00),
    warningContainer: Color(0xFF5C4100),
    onWarningContainer: Color(0xFFFFF0CE),
    info: Color(0xFF83D2F4),
    onInfo: Color(0xFF003548),
    infoContainer: Color(0xFF16445B),
    onInfoContainer: Color(0xFFE2F6FF),
  );

  @override
  AppSemanticColors copyWith({
    Color? success,
    Color? onSuccess,
    Color? successContainer,
    Color? onSuccessContainer,
    Color? warning,
    Color? onWarning,
    Color? warningContainer,
    Color? onWarningContainer,
    Color? info,
    Color? onInfo,
    Color? infoContainer,
    Color? onInfoContainer,
  }) => AppSemanticColors(
    success: success ?? this.success,
    onSuccess: onSuccess ?? this.onSuccess,
    successContainer: successContainer ?? this.successContainer,
    onSuccessContainer: onSuccessContainer ?? this.onSuccessContainer,
    warning: warning ?? this.warning,
    onWarning: onWarning ?? this.onWarning,
    warningContainer: warningContainer ?? this.warningContainer,
    onWarningContainer: onWarningContainer ?? this.onWarningContainer,
    info: info ?? this.info,
    onInfo: onInfo ?? this.onInfo,
    infoContainer: infoContainer ?? this.infoContainer,
    onInfoContainer: onInfoContainer ?? this.onInfoContainer,
  );

  @override
  AppSemanticColors lerp(covariant AppSemanticColors? other, double t) {
    if (other == null) return this;
    return AppSemanticColors(
      success: Color.lerp(success, other.success, t)!,
      onSuccess: Color.lerp(onSuccess, other.onSuccess, t)!,
      successContainer: Color.lerp(
        successContainer,
        other.successContainer,
        t,
      )!,
      onSuccessContainer: Color.lerp(
        onSuccessContainer,
        other.onSuccessContainer,
        t,
      )!,
      warning: Color.lerp(warning, other.warning, t)!,
      onWarning: Color.lerp(onWarning, other.onWarning, t)!,
      warningContainer: Color.lerp(
        warningContainer,
        other.warningContainer,
        t,
      )!,
      onWarningContainer: Color.lerp(
        onWarningContainer,
        other.onWarningContainer,
        t,
      )!,
      info: Color.lerp(info, other.info, t)!,
      onInfo: Color.lerp(onInfo, other.onInfo, t)!,
      infoContainer: Color.lerp(infoContainer, other.infoContainer, t)!,
      onInfoContainer: Color.lerp(onInfoContainer, other.onInfoContainer, t)!,
    );
  }
}
