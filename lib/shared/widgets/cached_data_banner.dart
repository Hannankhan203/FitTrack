import 'package:flutter/material.dart';

import '../../core/constants/app_spacing.dart';
import '../../core/theme/app_iconography.dart';
import '../../core/theme/app_semantic_colors.dart';
import 'app_action_button.dart';
import 'app_card.dart';

/// Subtle inline notice shown when previously cached remote data is displayed
/// during a temporary connectivity or backend outage.
class CachedDataBanner extends StatelessWidget {
  const CachedDataBanner({
    required this.cachedAt,
    this.detail,
    this.onRetry,
    this.retryKey,
    this.compact = false,
    super.key,
  });

  final DateTime cachedAt;
  final String? detail;
  final VoidCallback? onRetry;
  final Key? retryKey;
  final bool compact;

  String _formatTimestamp(BuildContext context) {
    final local = cachedAt.toLocal();
    final localizations = MaterialLocalizations.of(context);
    final date = localizations.formatMediumDate(local);
    final time = localizations.formatTimeOfDay(
      TimeOfDay.fromDateTime(local),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    return '$date at $time';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final semantic =
        theme.extension<AppSemanticColors>() ??
        (theme.brightness == Brightness.dark
            ? AppSemanticColors.dark
            : AppSemanticColors.light);
    final timestampText = 'Last updated ${_formatTimestamp(context)}';
    final headline = 'Showing cached data';

    return Semantics(
      container: true,
      liveRegion: true,
      label: detail == null
          ? '$headline. $timestampText'
          : '$headline. $detail $timestampText',
      child: AppCard(
        color: semantic.infoContainer,
        padding: EdgeInsets.all(compact ? AppSpacing.sm : AppSpacing.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            ExcludeSemantics(
              child: Icon(
                Icons.cloud_off_outlined,
                size: AppIconSizes.standard,
                color: semantic.onInfoContainer,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    headline,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: semantic.onInfoContainer,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs / 2),
                  Text(
                    detail == null
                        ? timestampText
                        : '$detail · $timestampText',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: semantic.onInfoContainer,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
            if (onRetry != null) ...[
              const SizedBox(width: AppSpacing.xs),
              AppActionButton(
                key: retryKey,
                label: 'Retry',
                variant: AppButtonVariant.text,
                onPressed: onRetry,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
