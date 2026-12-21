import 'package:flutter/material.dart';

import '../../core/constants/app_spacing.dart';
import '../../core/theme/app_surface_colors.dart';

/// A restrained, prominent surface for content that deserves emphasis.
///
/// Use [gradient] or [accentColor] only when the content has a real focal
/// point. Ordinary sections and metric collections should use their own
/// patterns instead of being wrapped in this surface.
class FeatureSurface extends StatelessWidget {
  const FeatureSurface({
    required this.child,
    this.padding = const EdgeInsets.all(AppSpacing.card),
    this.accentColor,
    this.gradient,
    super.key,
  }) : assert(accentColor == null || gradient == null);

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? accentColor;
  final Gradient? gradient;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final baseSurface =
        theme.extension<AppSurfaceColors>()?.base ?? theme.colorScheme.surface;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppRadii.hero),
      side: BorderSide(color: theme.colorScheme.outlineVariant),
    );

    return Material(
      color: gradient == null ? baseSurface : Colors.transparent,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: BoxDecoration(
          gradient: gradient,
          borderRadius: BorderRadius.circular(AppRadii.hero),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (accentColor != null)
              SizedBox(
                height: AppSpacing.xs,
                child: ColoredBox(color: accentColor!),
              ),
            Padding(padding: padding, child: child),
          ],
        ),
      ),
    );
  }
}
