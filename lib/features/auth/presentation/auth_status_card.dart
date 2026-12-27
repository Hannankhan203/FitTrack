import 'package:flutter/material.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_iconography.dart';
import '../../../core/theme/app_semantic_colors.dart';
import 'auth_motion_widgets.dart';

enum AuthStatusTone { info, success, error }

/// Shared status feedback card for authentication notices, errors, and
/// completion states using FitTrack's semantic containers.
class AuthStatusCard extends StatelessWidget {
  const AuthStatusCard({
    required this.message,
    this.title,
    this.tone = AuthStatusTone.info,
    this.icon,
    this.messageKey,
    this.trailing,
    this.liveRegion = false,
    this.animateIcon = false,
    super.key,
  });

  final String message;
  final String? title;
  final AuthStatusTone tone;
  final IconData? icon;
  final Key? messageKey;
  final Widget? trailing;
  final bool liveRegion;
  final bool animateIcon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final semantic =
        theme.extension<AppSemanticColors>() ??
        (theme.brightness == Brightness.dark
            ? AppSemanticColors.dark
            : AppSemanticColors.light);

    final (surfaceColor, foregroundColor, defaultIcon) = switch (tone) {
      AuthStatusTone.info => (
        semantic.infoContainer,
        semantic.onInfoContainer,
        Icons.info_outline_rounded,
      ),
      AuthStatusTone.success => (
        semantic.successContainer,
        semantic.onSuccessContainer,
        Icons.check_circle_outline_rounded,
      ),
      AuthStatusTone.error => (
        colors.errorContainer,
        colors.onErrorContainer,
        Icons.error_outline_rounded,
      ),
    };

    final card = DecoratedBox(
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: BorderRadius.circular(AppRadii.card),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(
              child: animateIcon
                  ? AuthSuccessIconReveal(
                      child: Icon(
                        icon ?? defaultIcon,
                        color: foregroundColor,
                        size: AppIconSizes.standard,
                      ),
                    )
                  : Icon(
                      icon ?? defaultIcon,
                      color: foregroundColor,
                      size: AppIconSizes.standard,
                    ),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (title != null && title!.trim().isNotEmpty) ...[
                    Text(
                      title!,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: foregroundColor,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                  ],
                  Text(
                    message,
                    key: messageKey,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: foregroundColor,
                    ),
                  ),
                ],
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: AppSpacing.xs),
              IconTheme.merge(
                data: IconThemeData(color: foregroundColor),
                child: trailing!,
              ),
            ],
          ],
        ),
      ),
    );

    if (!liveRegion) {
      return card;
    }

    return Semantics(container: true, liveRegion: true, child: card);
  }
}
