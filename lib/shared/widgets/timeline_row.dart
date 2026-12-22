import 'package:flutter/material.dart';

import '../../core/constants/app_spacing.dart';

/// Compact chronological row; it does not impose a card around each record.
class TimelineRow extends StatelessWidget {
  const TimelineRow({
    required this.title,
    this.metadata,
    this.leading,
    this.trailing,
    this.onTap,
    this.isLast = false,
    super.key,
  });

  final String title;
  final String? metadata;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final marker = leading ?? _TimelineMarker(isLast: isLast);
    final content = Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(width: 28, child: Center(child: marker)),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleSmall),
                if (metadata != null) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    metadata!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: AppSpacing.sm),
            Flexible(child: trailing!),
          ],
        ],
      ),
    );

    if (onTap == null) return content;
    final primary = theme.colorScheme.primary;
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadii.compact),
        overlayColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.pressed)) {
            return primary.withValues(alpha: 0.16);
          }
          if (states.contains(WidgetState.focused)) {
            return primary.withValues(alpha: 0.12);
          }
          if (states.contains(WidgetState.hovered)) {
            return primary.withValues(alpha: 0.08);
          }
          return null;
        }),
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: AppSizes.minimumTapTarget,
          ),
          child: content,
        ),
      ),
    );
  }
}

class _TimelineMarker extends StatelessWidget {
  const _TimelineMarker({required this.isLast});

  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return ExcludeSemantics(
      child: SizedBox(
        width: AppSpacing.md,
        height: 44,
        child: Column(
          children: [
            Container(
              width: AppSpacing.sm,
              height: AppSpacing.sm,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            if (!isLast)
              Expanded(
                child: Container(
                  width: 1,
                  color: color.withValues(alpha: 0.35),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
