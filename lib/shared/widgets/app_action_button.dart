import 'package:flutter/material.dart';

import '../../core/constants/app_spacing.dart';
import '../../core/theme/app_iconography.dart';
import '../../core/theme/app_surface_colors.dart';

enum AppButtonVariant { primary, secondary, text, destructive }

/// Shared action button with theme-based variants and a duplicate-safe loading
/// presentation. The caller continues to own the action and busy state.
class AppActionButton extends StatelessWidget {
  const AppActionButton({
    required this.label,
    required this.onPressed,
    this.variant = AppButtonVariant.primary,
    this.leadingIcon,
    this.isLoading = false,
    this.expand = false,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final AppButtonVariant variant;
  final IconData? leadingIcon;
  final bool isLoading;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final surfaces = theme.extension<AppSurfaceColors>();
    final effectiveOnPressed = isLoading ? null : onPressed;
    final sizeStyle = ButtonStyle(
      minimumSize: WidgetStatePropertyAll(
        expand
            ? const Size.fromHeight(AppSizes.buttonHeight)
            : const Size(AppSizes.minimumTapTarget, AppSizes.buttonHeight),
      ),
    );
    final disabledDestructiveForeground = theme.colorScheme.onSurface
        .withValues(alpha: 0.38);
    final destructiveStyle = ButtonStyle(
      foregroundColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) {
          return disabledDestructiveForeground;
        }
        return theme.colorScheme.error;
      }),
      iconColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) {
          return disabledDestructiveForeground;
        }
        return theme.colorScheme.error;
      }),
      overlayColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) {
          return null;
        }
        if (states.contains(WidgetState.pressed)) {
          return theme.colorScheme.error.withValues(alpha: 0.16);
        }
        if (states.contains(WidgetState.focused)) {
          return theme.colorScheme.error.withValues(alpha: 0.12);
        }
        if (states.contains(WidgetState.hovered)) {
          return theme.colorScheme.error.withValues(alpha: 0.08);
        }
        return null;
      }),
      side: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) {
          return BorderSide(
            color: theme.colorScheme.onSurface.withValues(alpha: 0.12),
          );
        }
        if (states.contains(WidgetState.focused)) {
          return BorderSide(color: theme.colorScheme.error, width: 1.5);
        }
        return BorderSide(color: theme.colorScheme.error);
      }),
    );
    final spinnerColor = variant == AppButtonVariant.destructive
        ? disabledDestructiveForeground
        : (surfaces?.disabledContent ?? disabledDestructiveForeground);
    final child = Semantics(
      liveRegion: isLoading,
      label: label,
      child: ExcludeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isLoading) ...[
              SizedBox.square(
                dimension: AppIconSizes.small,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: spinnerColor,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
            ] else if (leadingIcon != null) ...[
              Icon(leadingIcon, size: AppIconSizes.standard),
              const SizedBox(width: AppSpacing.sm),
            ],
            Flexible(child: Text(label, textAlign: TextAlign.center)),
          ],
        ),
      ),
    );

    return switch (variant) {
      AppButtonVariant.primary => FilledButton(
        onPressed: effectiveOnPressed,
        style: sizeStyle,
        child: child,
      ),
      AppButtonVariant.secondary => OutlinedButton(
        onPressed: effectiveOnPressed,
        style: sizeStyle,
        child: child,
      ),
      AppButtonVariant.text => TextButton(
        onPressed: effectiveOnPressed,
        style: sizeStyle,
        child: child,
      ),
      AppButtonVariant.destructive => OutlinedButton(
        onPressed: effectiveOnPressed,
        style: sizeStyle.merge(destructiveStyle),
        child: child,
      ),
    };
  }
}
