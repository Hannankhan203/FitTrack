import 'package:flutter/material.dart';

import '../../core/constants/app_spacing.dart';
import 'app_card.dart';

/// Quiet branded empty state for a destination with no feature behavior yet.
class DestinationEmptyState extends StatelessWidget {
  const DestinationEmptyState({
    required this.icon,
    required this.message,
    super.key,
  });

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return AppCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: colors.primary, size: 24),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Text(message, style: Theme.of(context).textTheme.bodyLarge),
          ),
        ],
      ),
    );
  }
}
