import 'package:flutter/material.dart';

import '../../core/constants/app_spacing.dart';

/// Reusable heading and optional supporting text for page sections.
class SectionHeader extends StatelessWidget {
  const SectionHeader({
    required this.title,
    this.subtitle,
    this.prominent = false,
    super.key,
  });

  final String title;
  final String? subtitle;
  final bool prominent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: prominent
              ? theme.textTheme.headlineSmall
              : theme.textTheme.titleLarge,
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
      ],
    );
  }
}
