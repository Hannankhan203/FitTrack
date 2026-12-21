import 'package:flutter/material.dart';

import '../../core/constants/app_spacing.dart';
import '../../core/theme/app_iconography.dart';
import '../../core/theme/app_surface_colors.dart';
import 'app_card.dart';

/// Quiet branded empty state for a destination with no feature behavior yet.
class DestinationEmptyState extends StatelessWidget {
  const DestinationEmptyState({
    required this.icon,
    required this.message,
    this.title,
    this.action,
    super.key,
  });

  final IconData icon;
  final String message;
  final String? title;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final surfaces =
        theme.extension<AppSurfaceColors>() ??
        (theme.brightness == Brightness.dark
            ? AppSurfaceColors.dark
            : AppSurfaceColors.light);
    final messageStyle = title == null
        ? theme.textTheme.bodyMedium
        : theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          );
    return AppCard(
      color: surfaces.raised,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: AppSizes.compactIconWell,
                height: AppSizes.compactIconWell,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: surfaces.selected,
                  borderRadius: BorderRadius.circular(AppRadii.control),
                ),
                child: FitTrackIcon(
                  icon: icon,
                  role: AppIconRole.brand,
                  size: AppIconSizes.standard,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (title != null)
                      Text(title!, style: theme.textTheme.titleMedium),
                    if (title != null) const SizedBox(height: AppSpacing.xs),
                    Text(message, style: messageStyle),
                  ],
                ),
              ),
            ],
          ),
          if (action != null) ...[
            const SizedBox(height: AppSpacing.md),
            Align(alignment: AlignmentDirectional.centerEnd, child: action!),
          ],
        ],
      ),
    );
  }
}
