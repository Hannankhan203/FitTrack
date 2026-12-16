import 'package:flutter/material.dart';

import '../../core/constants/app_spacing.dart';

/// Reusable heading and optional supporting text for page sections.
class SectionHeader extends StatelessWidget {
  const SectionHeader({
    required this.title,
    this.subtitle,
    this.prominent = false,
    this.metadata,
    this.action,
    super.key,
  });

  final String title;
  final String? subtitle;
  final bool prominent;
  final String? metadata;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                title,
                style: prominent
                    ? theme.textTheme.headlineSmall
                    : theme.textTheme.titleLarge,
              ),
            ),
            if (action != null) ...[
              const SizedBox(width: AppSpacing.sm),
              Flexible(child: action!),
            ],
          ],
        ),
        if (subtitle != null) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            subtitle!,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        if (metadata != null) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            metadata!,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }
}
