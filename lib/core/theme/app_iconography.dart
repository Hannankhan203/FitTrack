import 'package:flutter/material.dart';

import '../constants/app_spacing.dart';
import 'app_colors.dart';
import 'app_semantic_colors.dart';
import 'app_surface_colors.dart';

/// Shared glyph dimensions. Interactive controls keep their separate 48 px
/// hit-target tokens in [AppSizes].
abstract final class AppIconSizes {
  static const double small = 16;
  static const double standard = 20;
  static const double navigation = 24;
  static const double prominent = 24;
  static const double feature = 28;
  static const double large = 32;
  static const double emptyState = 40;
  static const double illustration = 48;
}

/// Meaningful icon colors, kept separate from icon shape selection.
enum AppIconRole {
  brand,
  activity,
  workout,
  nutrition,
  progress,
  success,
  warning,
  error,
  information,
  muted,
  disabled,
}

abstract final class AppIconStyle {
  static Color colorFor(BuildContext context, AppIconRole role) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isLight = theme.brightness == Brightness.light;
    final semantic =
        theme.extension<AppSemanticColors>() ??
        (isLight ? AppSemanticColors.light : AppSemanticColors.dark);
    final surfaces =
        theme.extension<AppSurfaceColors>() ??
        (isLight ? AppSurfaceColors.light : AppSurfaceColors.dark);
    return switch (role) {
      AppIconRole.brand => colors.primary,
      AppIconRole.activity ||
      AppIconRole.workout => AppColors.dataBlueOf(theme.brightness),
      AppIconRole.nutrition => colors.tertiary,
      AppIconRole.progress => colors.secondary,
      AppIconRole.success => semantic.success,
      AppIconRole.warning => semantic.warning,
      AppIconRole.error => colors.error,
      AppIconRole.information => semantic.info,
      AppIconRole.muted => colors.onSurfaceVariant,
      AppIconRole.disabled => surfaces.disabledContent,
    };
  }
}

/// A Material Icon with a named size role and optional semantic color/label.
/// Directional Material glyphs continue to follow the ambient text direction.
class FitTrackIcon extends StatelessWidget {
  const FitTrackIcon({
    required this.icon,
    this.size = AppIconSizes.standard,
    this.role,
    this.semanticLabel,
    super.key,
  });

  final IconData icon;
  final double size;
  final AppIconRole? role;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) => Icon(
    icon,
    size: size,
    color: role == null ? null : AppIconStyle.colorFor(context, role!),
    semanticLabel: semanticLabel,
  );
}
