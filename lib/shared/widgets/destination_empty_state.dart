import 'package:flutter/material.dart';

import '../../core/constants/app_spacing.dart';
import '../../core/theme/app_iconography.dart';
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
    return AppCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FitTrackIcon(
            icon: icon,
            role: AppIconRole.brand,
            size: AppIconSizes.navigation,
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Text(message, style: Theme.of(context).textTheme.bodyLarge),
          ),
        ],
      ),
    );
  }
}
