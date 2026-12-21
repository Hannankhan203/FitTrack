import 'package:flutter/material.dart';

import '../../core/constants/app_spacing.dart';
import '../../core/theme/app_iconography.dart';
import '../../core/theme/app_semantic_colors.dart';
import '../../core/theme/app_surface_colors.dart';
import '../../core/theme/app_typography.dart';

enum MetricEmphasis { compact, prominent }

enum MetricTone { normal, success, warning, error }

/// Displays caller-provided metric text without calculating or inventing data.
class MetricTile extends StatelessWidget {
  const MetricTile({
    required this.label,
    required this.value,
    this.unit,
    this.supportingText,
    this.statusLabel,
    this.emphasis = MetricEmphasis.compact,
    this.tone = MetricTone.normal,
    this.centered = false,
    super.key,
  }) : assert((tone == MetricTone.normal) == (statusLabel == null));

  final String label;
  final String value;
  final String? unit;
  final String? supportingText;
  final String? statusLabel;
  final MetricEmphasis emphasis;
  final MetricTone tone;
  final bool centered;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final surfaces =
        theme.extension<AppSurfaceColors>() ??
        (isDark ? AppSurfaceColors.dark : AppSurfaceColors.light);
    final semantic =
        theme.extension<AppSemanticColors>() ??
        (isDark ? AppSemanticColors.dark : AppSemanticColors.light);
    final valueColor = switch (tone) {
      MetricTone.normal => theme.colorScheme.onSurface,
      MetricTone.success => semantic.success,
      MetricTone.warning => semantic.warning,
      MetricTone.error => theme.colorScheme.error,
    };
    final alignment = centered
        ? CrossAxisAlignment.center
        : CrossAxisAlignment.start;
    final textAlign = centered ? TextAlign.center : TextAlign.start;
    final valueStyle =
        (emphasis == MetricEmphasis.prominent
                ? AppTypography.metricMedium(theme.brightness)
                : AppTypography.metricCompact(theme.brightness))
            .copyWith(color: valueColor);
    final statusIcon = switch (tone) {
      MetricTone.normal => null,
      MetricTone.success => Icons.check_circle_outline,
      MetricTone.warning => Icons.warning_amber_rounded,
      MetricTone.error => Icons.error_outline,
    };

    return Semantics(
      container: true,
      label: [
        label,
        value,
        if (unit != null) unit,
        if (supportingText != null) supportingText,
        if (statusLabel != null) statusLabel,
      ].join(', '),
      child: ExcludeSemantics(
        child: Container(
          constraints: const BoxConstraints(minWidth: 112, minHeight: 88),
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: surfaces.raised,
            borderRadius: BorderRadius.circular(AppRadii.control),
            border: Border.all(color: theme.colorScheme.outlineVariant),
          ),
          child: Column(
            crossAxisAlignment: alignment,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                textAlign: textAlign,
                style: theme.textTheme.labelMedium,
              ),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                alignment: centered
                    ? WrapAlignment.center
                    : WrapAlignment.start,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppSpacing.xs,
                children: [
                  Text(value, textAlign: textAlign, style: valueStyle),
                  if (unit != null)
                    Text(
                      unit!,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
              if (supportingText != null) ...[
                const SizedBox(height: AppSpacing.xs),
                Text(
                  supportingText!,
                  textAlign: textAlign,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
              if (statusLabel != null) ...[
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  alignment: centered
                      ? WrapAlignment.center
                      : WrapAlignment.start,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: AppSpacing.xs,
                  children: [
                    Icon(
                      statusIcon,
                      size: AppIconSizes.small,
                      color: valueColor,
                    ),
                    Text(
                      statusLabel!,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: valueColor,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
