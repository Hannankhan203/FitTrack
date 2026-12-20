import 'package:flutter/material.dart';

import '../../core/constants/app_spacing.dart';

/// Reusable heading and optional supporting text for page sections.
class SectionHeader extends StatelessWidget {
  const SectionHeader({
    required this.title,
    this.subtitle,
    this.prominent = false,
    this.metadata,
    this.leading,
    this.action,
    this.semanticHeader = true,
    super.key,
  });

  final String title;
  final String? subtitle;
  final bool prominent;
  final String? metadata;
  final Widget? leading;
  final Widget? action;
  final bool semanticHeader;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final title = _title(theme);
            if (action == null || constraints.maxWidth < 480) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      if (leading != null) ...[
                        leading!,
                        const SizedBox(width: AppSpacing.sm),
                      ],
                      Expanded(child: title),
                    ],
                  ),
                  if (action != null) ...[
                    const SizedBox(height: AppSpacing.sm),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: action!,
                    ),
                  ],
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (leading != null) ...[
                  leading!,
                  const SizedBox(width: AppSpacing.sm),
                ],
                Expanded(child: title),
                const SizedBox(width: AppSpacing.sm),
                Flexible(child: action!),
              ],
            );
          },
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

  Widget _title(ThemeData theme) {
    final text = Text(
      title,
      style: prominent
          ? theme.textTheme.headlineSmall
          : theme.textTheme.titleLarge,
    );
    if (!semanticHeader) return text;
    return Semantics(
      container: true,
      header: true,
      label: title,
      child: ExcludeSemantics(child: text),
    );
  }
}
