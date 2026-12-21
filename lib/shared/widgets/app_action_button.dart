import 'package:flutter/material.dart';

import '../../core/constants/app_spacing.dart';
import '../../core/theme/app_iconography.dart';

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
    final effectiveOnPressed = isLoading ? null : onPressed;
    final sizeStyle = ButtonStyle(
      minimumSize: WidgetStatePropertyAll(
        expand
            ? const Size.fromHeight(AppSizes.buttonHeight)
            : const Size(AppSizes.minimumTapTarget, AppSizes.buttonHeight),
      ),
    );
    final destructiveStyle = ButtonStyle(
      foregroundColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) {
          return theme.colorScheme.onSurface.withValues(alpha: 0.38);
        }
        return theme.colorScheme.error;
      }),
      side: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) {
          return BorderSide(
            color: theme.colorScheme.onSurface.withValues(alpha: 0.12),
          );
        }
        return BorderSide(color: theme.colorScheme.error);
      }),
    );
    final child = Semantics(
      liveRegion: isLoading,
      label: label,
      child: ExcludeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isLoading) ...[
              const SizedBox.square(
                dimension: AppIconSizes.small,
                child: CircularProgressIndicator(strokeWidth: 2),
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
